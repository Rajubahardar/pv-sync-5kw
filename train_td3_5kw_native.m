function train_td3_5kw_native()
clc; close all; rng(42, 'twister');
out_dir = fullfile(pwd, 'optionC_5kw_v4');
if ~isfolder(out_dir), mkdir(out_dir); end

% Exact 5 kW parameters matching run_optionC_5kw_v3.m
p.Pn = 5000.0; p.Vn_LL = 400.0; p.fn = 50.0; p.wn = 2*pi*p.fn;
p.Vr = sqrt(2)*p.Vn_LL/sqrt(3); p.Vdc_ref = 750.0; p.Zb = p.Vn_LL^2/p.Pn;
p.Ls = 3.6e-3; p.Rs = 0.09; p.Lg = 1.8e-3; p.Rg = 0.06;
p.Dp0 = p.Pn/(p.wn^2*0.005); p.tau_f = 0.020; p.J0 = p.Dp0*p.tau_f;
p.Dq = p.Pn/(0.05*p.Vr); p.tau_v = 0.030; p.K_exc = p.wn*p.Dq*p.tau_v;
p.Mfif0 = p.Vr/p.wn; p.w_min = 2*pi*47.5; p.w_max = 2*pi*52.5;
p.Mf_min = 0.2*p.Mfif0; p.Mf_max = 2.5*p.Mfif0;
p.V_oc = 600.0; p.I_sc = 12.9; p.V_mpp = 500.0; p.I_mpp = 12.0;
p.Vth = (p.V_mpp - p.V_oc)/log((p.I_sc - p.I_mpp)/p.I_sc);
p.I0 = p.I_sc/(exp(p.V_oc/p.Vth) - 1.0); p.P_mpp0 = p.V_mpp*p.I_mpp;
p.C_pv = 470e-6; p.L_b = 5.0e-3; p.R_b = 0.15;
p.C_dc = 1100e-6; p.R_bleed = 10000.0;
p.Kp_dc = 40.0; p.Ki_dc = 400.0; p.Kp_i = 8.0;

% Networks (exact schema of td3_igbt15khz_pareto_optimal_weights.mat)
A = mlp_init(8, 128, 2, 3e-3); Atgt = A;
Q1 = mlp_init(10, 128, 1, 3e-3); Q1tgt = Q1;
Q2 = mlp_init(10, 128, 1, 3e-3); Q2tgt = Q2;
mA = adam_zeros(A); vA = adam_zeros(A);
mQ1 = adam_zeros(Q1); vQ1 = adam_zeros(Q1);
mQ2 = adam_zeros(Q2); vQ2 = adam_zeros(Q2);

% Replay buffer & TD3 hyperparameters
max_buf = 60000; buf_cnt = 0; buf_ptr = 1;
bS = zeros(8, max_buf); bA = zeros(2, max_buf); bR = zeros(1, max_buf);
bS2 = zeros(8, max_buf); bD = zeros(1, max_buf);
N_ep = 150; N_rl = 1000; dt_rl = 5e-3; sub = 25; dt = dt_rl/sub;
B = 64; gamma_d = 0.98; tau_t = 0.005; lr_a = 3e-4; lr_q = 8e-4;
warmup = 4000; upd_every = 5; pol_delay = 2; g_step = 0; t_ad_q = 0; t_ad_a = 0;

ep_returns = zeros(N_ep, 1); val_eps = []; val_scores = [];
best_score = inf; best_A = A;

fprintf('=== TRAINING 5 kW-NATIVE TD3 (128x128 LN-SiLU, %d eps) ===\n', N_ep);
t_start = tic;
for ep = 1:N_ep
    % Domain randomization across strong & weak grids
    if mod(ep, 2) == 1
        SCR = 10.0 + 15.0*rand; XR = 6.0 + 6.0*rand;
        Qstep = -1500.0 + 3000.0*rand; drp = 0;
    else
        SCR = 2.0 + 3.0*rand; XR = 1.5 + 2.5*rand;
        Qstep = -500.0 + 1000.0*rand; drp = 1;
    end
    Pstep = 2000.0 + 3000.0*rand;
    t_p = 1.6 + 0.8*rand;
    G_drop = 700.0 + 300.0*rand;
    sag_amp = 0.90 + 0.10*rand;
    expl = max(0.05, 0.45 * (1.0 - (ep - 1) / (0.85 * N_ep)));

    Zg = p.Zb/SCR; R_l = Zg/sqrt(1 + XR^2); L_l = R_l*XR/p.wn;
    Z_t = complex(p.Rs + p.Rg + R_l, p.wn*(p.Ls + p.Lg + L_l));
    Z_g = complex(p.Rg + R_l, p.wn*(p.Lg + L_l));

    delta = 0.0; w = p.wn; Mfif = p.Mfif0;
    V_pv = 595.0; I_b = 0.0; V_dc = p.Vdc_ref; int_dc = 0.0;
    v_pcc_f = p.Vr; P_lp = 0.0;
    f_prev_rl = p.fn; J_sc_prev = 1.0; Dp_sc_prev = 1.0; a_prev = [0; 0];
    ep_ret = 0.0;

    for step = 1:N_rl
        t0 = 1.0 + (step - 1)*dt_rl;
        P_set = Pstep * double(t0 >= t_p);
        Q_set = Qstep * double(t0 >= 3.0);
        en_Q  = double(drp || t0 >= 4.0);
        G_irr = 1000.0 - (1000.0 - G_drop)*double(t0 >= 4.5);
        vg_m  = p.Vr * (sag_amp*double(t0 >= 5.0 && t0 < 5.3) + double(t0 < 5.0 || t0 >= 5.3));

        f_now = w/(2*pi);
        e_c = w*Mfif*exp(1j*delta);
        if abs(e_c) > 0.5*V_dc, e_c = e_c*(0.5*V_dc/abs(e_c)); end
        vm = abs(vg_m + ((e_c - vg_m)/Z_t)*Z_g);
        obs = [(f_now - p.fn)/p.fn;
               min(2.0, max(-2.0, ((f_now - f_prev_rl)/dt_rl)/10.0));
               (P_set - P_lp)/p.Pn;
               (p.Vr - vm)/p.Vr;
               (V_dc - p.Vdc_ref)/p.Vdc_ref;
               min(1.5, max(-0.5, (p.P_mpp0*(G_irr/1000.0) - P_lp)/p.Pn));
               (J_sc_prev - 1.0)/5.0;
               (Dp_sc_prev - 1.0)/2.5];

        if g_step < warmup
            a = max(-1.0, min(1.0, -1.0 + 2.0*rand(2,1)));
        else
            [a_det, ~] = mlp_fwd(obs, A, true);
            a = max(-1.0, min(1.0, a_det + expl*randn(2,1)));
        end
        if a(1) >= 0, J_sc = 1.0 + 5.0*a(1); else, J_sc = 1.0 + 0.75*a(1); end
        if a(2) >= 0, Dp_sc = 1.0 + 2.5*a(2); else, Dp_sc = 1.0 + 0.50*a(2); end
        J_adp = J_sc*p.J0; Dp_adp = Dp_sc*p.Dp0;
        f_prev_rl = f_now;

        sum_df2 = 0.0; df_pk = 0.0; sum_dp2 = 0.0; sum_dv2 = 0.0;
        for m_sub = 1:sub
            e_c = w*Mfif*exp(1j*delta);
            if abs(e_c) > 0.5*V_dc, e_c = e_c*(0.5*V_dc/abs(e_c)); end
            I_c = (e_c - vg_m)/Z_t;
            S_e = 1.5*e_c*conj(I_c);
            P_inst = real(S_e); Q_inst = imag(S_e); Te = P_inst/w;
            vm = abs(vg_m + I_c*Z_g);
            Q_err = (Q_set - Q_inst) + en_Q*p.Dq*(p.Vr - v_pcc_f);
            v_pcc_f = v_pcc_f + (dt/0.002)*(vm - v_pcc_f);
            w = min(p.w_max, max(p.w_min, w + dt*((P_set/p.wn - Te - Dp_adp*(w - p.wn))/J_adp)));
            delta = delta + dt*(w - p.wn);
            Mfif = min(p.Mf_max, max(p.Mf_min, Mfif + dt*(Q_err/p.K_exc)));
            P_lp = P_lp + (dt/0.010)*(P_inst - P_lp);

            i_dc_inv = P_inst/max(V_dc, 50.0);
            I_ph = p.I_sc*(G_irr/1000.0);
            I_pv = max(0.0, I_ph - p.I0*(exp(min(V_pv/p.Vth, 30.0)) - 1.0));
            err_dc = p.Vdc_ref - V_dc;
            if ~(V_dc > 1.05*p.Vdc_ref && err_dc < 0)
                int_dc = min(15.0, max(-15.0, int_dc + dt*err_dc));
            end
            P_req = min(1.03*p.P_mpp0*(G_irr/1000.0), max(0.0, P_lp + p.Kp_dc*err_dc + p.Ki_dc*int_dc));
            Ib_ref = min(1.02*I_ph, max(0.0, P_req/max(V_pv, 100.0)));
            d_ff = 1.0 - V_pv/max(V_dc, V_pv + 10.0);
            d_b = min(0.85, max(0.0, d_ff + p.Kp_i*(Ib_ref - I_b)/max(V_dc, 100.0)));
            V_pv = min(610.0, max(100.0, V_pv + dt*(I_pv - I_b)/p.C_pv));
            I_b = max(0.0, I_b + dt*(V_pv - p.R_b*I_b - (1.0 - d_b)*V_dc)/p.L_b);
            V_dc = min(1200.0, max(200.0, V_dc + dt*((1.0 - d_b)*I_b - i_dc_inv - V_dc/p.R_bleed)/p.C_dc));

            df_n = abs(w/(2*pi) - p.fn);
            df_pk = max(df_pk, df_n); sum_df2 = sum_df2 + df_n^2;
            sum_dp2 = sum_dp2 + (P_inst - P_set)^2;
            sum_dv2 = sum_dv2 + (V_dc - p.Vdc_ref)^2;
        end
        if ~isfinite(V_dc) || ~isfinite(w), break; end

        f_end = w/(2*pi);
        rc_hzs = abs(f_end - f_prev_rl)/dt_rl;
        rc_q = rc_hzs / 1.5;
        if rc_q <= 2.0
            rc_pen = 2.56 * rc_q^2;
        else
            rc_pen = 2.56 * (4.0 * rc_q - 4.0);
        end
        r = -(0.30*(sqrt(sum_df2/sub)/0.02)^2 + ...
              1.60*(max(0.0, df_pk - 0.045)/0.03)^2 + ...
              rc_pen + ...
              0.015*(sqrt(sum_dp2/sub)/500.0)^2 + ...
              0.030*(sqrt(sum_dv2/sub)/15.0)^2 + ...
              0.002*sum((a - a_prev).^2));
        ep_ret = ep_ret + r;

        t1 = t0 + dt_rl;
        P_s1 = Pstep*double(t1 >= t_p);
        G_1 = 1000.0 - (1000.0 - G_drop)*double(t1 >= 4.5);
        vg_1 = p.Vr*(sag_amp*double(t1 >= 5.0 && t1 < 5.3) + double(t1 < 5.0 || t1 >= 5.3));
        e_1 = w*Mfif*exp(1j*delta);
        if abs(e_1) > 0.5*V_dc, e_1 = e_1*(0.5*V_dc/abs(e_1)); end
        vm1 = abs(vg_1 + ((e_1 - vg_1)/Z_t)*Z_g);
        obs2 = [(f_end - p.fn)/p.fn;
                min(2.0, max(-2.0, ((f_end - f_prev_rl)/dt_rl)/10.0));
                (P_s1 - P_lp)/p.Pn;
                (p.Vr - vm1)/p.Vr;
                (V_dc - p.Vdc_ref)/p.Vdc_ref;
                min(1.5, max(-0.5, (p.P_mpp0*(G_1/1000.0) - P_lp)/p.Pn));
                (J_sc - 1.0)/5.0;
                (Dp_sc - 1.0)/2.5];
        done_f = double(step == N_rl);

        bS(:,buf_ptr) = obs; bA(:,buf_ptr) = a; bR(buf_ptr) = r;
        bS2(:,buf_ptr) = obs2; bD(buf_ptr) = done_f;
        buf_ptr = buf_ptr + 1; if buf_ptr > max_buf, buf_ptr = 1; end
        buf_cnt = min(buf_cnt + 1, max_buf);
        J_sc_prev = J_sc; Dp_sc_prev = Dp_sc; a_prev = a; g_step = g_step + 1;

        % TD3 update
        if g_step >= warmup && mod(g_step, upd_every) == 0
            idx = randi(buf_cnt, 1, B);
            Sb = bS(:,idx); Ab = bA(:,idx); Rb = bR(idx); S2b = bS2(:,idx); Db = bD(idx);
            [a2, ~] = mlp_fwd(S2b, Atgt, true);
            noise = max(-0.25, min(0.25, 0.12*randn(2, B)));
            a2 = max(-1.0, min(1.0, a2 + noise));
            SA2 = [S2b; a2];
            [q1t, ~] = mlp_fwd(SA2, Q1tgt, false);
            [q2t, ~] = mlp_fwd(SA2, Q2tgt, false);
            y_tgt = Rb + gamma_d*(1.0 - Db).*min(q1t, q2t);

            SA = [Sb; Ab];
            [q1v, cQ1] = mlp_fwd(SA, Q1, false);
            [q2v, cQ2] = mlp_fwd(SA, Q2, false);
            [gQ1, ~] = mlp_bwd((2.0/B)*(q1v - y_tgt), cQ1, Q1, false);
            [gQ2, ~] = mlp_bwd((2.0/B)*(q2v - y_tgt), cQ2, Q2, false);
            gQ1 = clip_grads(gQ1, 1.0); gQ2 = clip_grads(gQ2, 1.0);
            t_ad_q = t_ad_q + 1;
            [Q1, mQ1, vQ1] = adam_step(Q1, gQ1, mQ1, vQ1, t_ad_q, lr_q);
            [Q2, mQ2, vQ2] = adam_step(Q2, gQ2, mQ2, vQ2, t_ad_q, lr_q);

            if mod(t_ad_q, pol_delay) == 0
                [ap, cAp] = mlp_fwd(Sb, A, true);
                [~, cQ1a] = mlp_fwd([Sb; ap], Q1, false);
                [~, dSA] = mlp_bwd((-1.0/B)*ones(1, B), cQ1a, Q1, false);
                [gA, ~] = mlp_bwd(dSA(9:10,:), cAp, A, true);
                gA = clip_grads(gA, 1.0);
                t_ad_a = t_ad_a + 1;
                [A, mA, vA] = adam_step(A, gA, mA, vA, t_ad_a, lr_a);
                Atgt = soft_update(Atgt, A, tau_t);
                Q1tgt = soft_update(Q1tgt, Q1, tau_t);
                Q2tgt = soft_update(Q2tgt, Q2, tau_t);
            end
        end
    end
    ep_returns(ep) = ep_ret;

    if mod(ep, 10) == 0 || ep == N_ep
        rs = eval_qs(p, 20.0, 10.0, 4000.0, 1500.0, 0, 800.0, 0.95, A);
        rw = eval_qs(p,  2.5,  2.0, 4000.0,    0.0, 1, 800.0, 0.95, A);
        sc_s = 0.40*(rs.df/0.0985) + 0.30*(rs.rc/8.20) + 0.15*(rs.fR/0.0128) + 0.15*(rs.pR/438.9);
        sc_w = 0.40*(rw.df/0.1056) + 0.30*(rw.rc/8.22) + 0.15*(rw.fR/0.0258) + 0.15*(rw.pR/951.4);
        vsc = 0.5*(sc_s + sc_w);
        val_eps(end+1) = ep; val_scores(end+1) = vsc;
        mark = '';
        if vsc < best_score
            best_score = vsc; best_A = A; mark = ' *BEST*';
        end
        fprintf('Ep %3d | ret=%7.1f | vsc=%.3f%s | S(df=%.4f RC=%.2f PR=%.0f) | W(df=%.4f RC=%.2f PR=%.0f) | %.1fs\n', ...
            ep, ep_ret, vsc, mark, rs.df, rs.rc, rs.pR, rw.df, rw.rc, rw.pR, toc(t_start));
    end
end

% Save exact schema matching td3_igbt15khz_pareto_optimal_weights.mat
S = best_A;
S.ep_returns = ep_returns; S.val_eps = val_eps(:); S.val_scores = val_scores(:);
save('td3_5kw_native_best_weights.mat', '-struct', 'S');
fprintf('[SAVED] td3_5kw_native_best_weights.mat (best val_score = %.3f vs Adapt=1.000)\n', best_score);

% Plot training curve
fig = figure('Visible','off','Color','w','Position',[80 80 1050 400]);
subplot(1,2,1); plot(1:N_ep, ep_returns, 'Color',[0.2 0.45 0.85],'LineWidth',1.1); hold on;
plot(1:N_ep, movmean(ep_returns, 10), 'r-', 'LineWidth', 1.8); grid on;
xlabel('Episode'); ylabel('Episode Return'); title('5 kW-Native TD3 Training Return');
legend('Raw','10-Ep MA','Location','southeast');
subplot(1,2,2); plot(val_eps, val_scores, 'bo-','LineWidth',1.6,'MarkerSize',5); hold on;
yline(1.0, 'k--', 'Analytical Adaptive = 1.000', 'LineWidth', 1.2); grid on;
xlabel('Episode'); ylabel('Composite Score (lower = better)'); title('Deterministic Test 1+2 Validation');
exportgraphics(fig, fullfile(out_dir, 'fig0_td3_5kw_training_curve.png'), 'Resolution', 300); close(fig);
end

function res = eval_qs(p, SCR, XR, Pstep, Qstep, drp, G_drop, sag_amp, A)
Zg = p.Zb/SCR; R_l = Zg/sqrt(1 + XR^2); L_l = R_l*XR/p.wn;
Z_t = complex(p.Rs + p.Rg + R_l, p.wn*(p.Ls + p.Lg + L_l));
Z_g = complex(p.Rg + R_l, p.wn*(p.Lg + L_l));
dt_rl = 5e-3; sub = 25; dt = dt_rl/sub; N_rl = 1000;
delta = 0.0; w = p.wn; Mfif = p.Mfif0; V_pv = 595.0; I_b = 0.0; V_dc = p.Vdc_ref; int_dc = 0.0;
v_pcc_f = p.Vr; P_lp = 0.0; f_prev_rl = p.fn; f_prev_k = p.fn; J_sc_prev = 1.0; Dp_sc_prev = 1.0;
max_df = 0.0; max_rc = 0.0; sum_df2 = 0.0; sum_dp2 = 0.0; n_k = 0;
for step = 1:N_rl
    t0 = 1.0 + (step - 1)*dt_rl;
    P_set = Pstep*double(t0 >= 2.0); Q_set = Qstep*double(t0 >= 3.0);
    en_Q = double(drp || t0 >= 4.0);
    G_irr = 1000.0 - (1000.0 - G_drop)*double(t0 >= 4.5);
    vg_m = p.Vr*(sag_amp*double(t0 >= 5.0 && t0 < 5.3) + double(t0 < 5.0 || t0 >= 5.3));
    f_now = w/(2*pi);
    e_c = w*Mfif*exp(1j*delta); if abs(e_c) > 0.5*V_dc, e_c = e_c*(0.5*V_dc/abs(e_c)); end
    vm = abs(vg_m + ((e_c - vg_m)/Z_t)*Z_g);
    obs = [(f_now - p.fn)/p.fn; min(2.0, max(-2.0, ((f_now - f_prev_rl)/dt_rl)/10.0));
           (P_set - P_lp)/p.Pn; (p.Vr - vm)/p.Vr; (V_dc - p.Vdc_ref)/p.Vdc_ref;
           min(1.5, max(-0.5, (p.P_mpp0*(G_irr/1000.0) - P_lp)/p.Pn));
           (J_sc_prev - 1.0)/5.0; (Dp_sc_prev - 1.0)/2.5];
    [a, ~] = mlp_fwd(obs, A, true);
    if a(1) >= 0, J_sc = 1.0 + 5.0*a(1); else, J_sc = 1.0 + 0.75*a(1); end
    if a(2) >= 0, Dp_sc = 1.0 + 2.5*a(2); else, Dp_sc = 1.0 + 0.50*a(2); end
    J_adp = J_sc*p.J0; Dp_adp = Dp_sc*p.Dp0; f_prev_rl = f_now; J_sc_prev = J_sc; Dp_sc_prev = Dp_sc;
    for m_sub = 1:sub
        e_c = w*Mfif*exp(1j*delta); if abs(e_c) > 0.5*V_dc, e_c = e_c*(0.5*V_dc/abs(e_c)); end
        I_c = (e_c - vg_m)/Z_t; S_e = 1.5*e_c*conj(I_c);
        P_inst = real(S_e); Q_inst = imag(S_e); Te = P_inst/w;
        vm = abs(vg_m + I_c*Z_g);
        Q_err = (Q_set - Q_inst) + en_Q*p.Dq*(p.Vr - v_pcc_f);
        v_pcc_f = v_pcc_f + (dt/0.002)*(vm - v_pcc_f);
        w = min(p.w_max, max(p.w_min, w + dt*((P_set/p.wn - Te - Dp_adp*(w - p.wn))/J_adp)));
        delta = delta + dt*(w - p.wn);
        Mfif = min(p.Mf_max, max(p.Mf_min, Mfif + dt*(Q_err/p.K_exc)));
        P_lp = P_lp + (dt/0.010)*(P_inst - P_lp);
        i_dc_inv = P_inst/max(V_dc, 50.0); I_ph = p.I_sc*(G_irr/1000.0);
        I_pv = max(0.0, I_ph - p.I0*(exp(min(V_pv/p.Vth, 30.0)) - 1.0));
        err_dc = p.Vdc_ref - V_dc;
        if ~(V_dc > 1.05*p.Vdc_ref && err_dc < 0), int_dc = min(15.0, max(-15.0, int_dc + dt*err_dc)); end
        P_req = min(1.03*p.P_mpp0*(G_irr/1000.0), max(0.0, P_lp + p.Kp_dc*err_dc + p.Ki_dc*int_dc));
        Ib_ref = min(1.02*I_ph, max(0.0, P_req/max(V_pv, 100.0)));
        d_b = min(0.85, max(0.0, 1.0 - V_pv/max(V_dc, V_pv + 10.0) + p.Kp_i*(Ib_ref - I_b)/max(V_dc, 100.0)));
        V_pv = min(610.0, max(100.0, V_pv + dt*(I_pv - I_b)/p.C_pv));
        I_b = max(0.0, I_b + dt*(V_pv - p.R_b*I_b - (1.0 - d_b)*V_dc)/p.L_b);
        V_dc = min(1200.0, max(200.0, V_dc + dt*((1.0 - d_b)*I_b - i_dc_inv - V_dc/p.R_bleed)/p.C_dc));
        if t0 >= 1.05
            df = abs(w/(2*pi) - p.fn); max_df = max(max_df, df);
            sum_df2 = sum_df2 + df^2; sum_dp2 = sum_dp2 + (P_inst - P_set)^2; n_k = n_k + 1;
        end
    end
    f_end = w/(2*pi);
    if t0 >= 1.05, max_rc = max(max_rc, abs(f_end - f_prev_k)/dt_rl); f_prev_k = f_end; end
end
res = struct('df', max_df, 'rc', max_rc, 'fR', sqrt(sum_df2/max(1,n_k)), 'pR', sqrt(sum_dp2/max(1,n_k)));
end

function net = mlp_init(in_d, h_d, out_d, s_out)
net.net_0_weight = randn(h_d, in_d)*sqrt(1.0/in_d); net.net_0_bias = zeros(h_d, 1);
net.net_1_weight = ones(h_d, 1); net.net_1_bias = zeros(h_d, 1);
net.net_3_weight = randn(h_d, h_d)*sqrt(1.0/h_d); net.net_3_bias = zeros(h_d, 1);
net.net_4_weight = ones(h_d, 1); net.net_4_bias = zeros(h_d, 1);
net.net_6_weight = (2.0*rand(out_d, h_d) - 1.0)*s_out; net.net_6_bias = zeros(out_d, 1);
end

function s = adam_zeros(net)
fn = fieldnames(net); s = struct();
for i = 1:numel(fn), s.(fn{i}) = zeros(size(net.(fn{i}))); end
end

function [y, c] = mlp_fwd(X, net, use_tanh)
z1 = net.net_0_weight*X + net.net_0_bias;
zc1 = z1 - mean(z1, 1); inv1 = 1.0./sqrt(mean(zc1.^2, 1) + 1e-5); zh1 = zc1.*inv1;
ln1 = zh1.*net.net_1_weight + net.net_1_bias;
s1 = 1.0./(1.0 + exp(-max(-30.0, min(30.0, ln1)))); h1 = ln1.*s1;
z2 = net.net_3_weight*h1 + net.net_3_bias;
zc2 = z2 - mean(z2, 1); inv2 = 1.0./sqrt(mean(zc2.^2, 1) + 1e-5); zh2 = zc2.*inv2;
ln2 = zh2.*net.net_4_weight + net.net_4_bias;
s2 = 1.0./(1.0 + exp(-max(-30.0, min(30.0, ln2)))); h2 = ln2.*s2;
z3 = net.net_6_weight*h2 + net.net_6_bias;
if use_tanh, y = tanh(z3); else, y = z3; end
c = struct('X',X,'inv1',inv1,'zh1',zh1,'ln1',ln1,'s1',s1,'h1',h1, ...
           'inv2',inv2,'zh2',zh2,'ln2',ln2,'s2',s2,'h2',h2,'y',y);
end

function [g, dX] = mlp_bwd(dy, c, net, use_tanh)
if use_tanh, dz3 = dy.*(1.0 - c.y.^2); else, dz3 = dy; end
g.net_6_weight = dz3*c.h2'; g.net_6_bias = sum(dz3, 2);
dh2 = net.net_6_weight'*dz3;
dln2 = dh2.*(c.s2.*(1.0 + c.ln2.*(1.0 - c.s2)));
g.net_4_weight = sum(dln2.*c.zh2, 2); g.net_4_bias = sum(dln2, 2);
dzh2 = dln2.*net.net_4_weight; D = size(dzh2, 1);
dz2 = (c.inv2./D).*(D.*dzh2 - sum(dzh2,1) - c.zh2.*sum(dzh2.*c.zh2,1));
g.net_3_weight = dz2*c.h1'; g.net_3_bias = sum(dz2, 2);
dh1 = net.net_3_weight'*dz2;
dln1 = dh1.*(c.s1.*(1.0 + c.ln1.*(1.0 - c.s1)));
g.net_1_weight = sum(dln1.*c.zh1, 2); g.net_1_bias = sum(dln1, 2);
dzh1 = dln1.*net.net_1_weight;
dz1 = (c.inv1./D).*(D.*dzh1 - sum(dzh1,1) - c.zh1.*sum(dzh1.*c.zh1,1));
g.net_0_weight = dz1*c.X'; g.net_0_bias = sum(dz1, 2);
dX = net.net_0_weight'*dz1;
end

function g = clip_grads(g, max_n)
fn = fieldnames(g); sq = 0.0;
for i = 1:numel(fn), sq = sq + sum(g.(fn{i}).^2, 'all'); end
nrm = sqrt(sq);
if nrm > max_n && nrm > 0
    sc = max_n/nrm; for i = 1:numel(fn), g.(fn{i}) = g.(fn{i})*sc; end
end
end

function [net, m, v] = adam_step(net, g, m, v, t, lr)
b1 = 0.9; b2 = 0.999; ep = 1e-8;
c1 = 1.0 - b1^t; c2 = 1.0 - b2^t; fn = fieldnames(net);
for i = 1:numel(fn)
    k = fn{i};
    m.(k) = b1*m.(k) + (1.0 - b1)*g.(k);
    v.(k) = b2*v.(k) + (1.0 - b2)*(g.(k).^2);
    net.(k) = net.(k) - lr*(m.(k)/c1)./(sqrt(v.(k)/c2) + ep);
end
end

function tgt = soft_update(tgt, src, tau)
fn = fieldnames(tgt);
for i = 1:numel(fn), k = fn{i}; tgt.(k) = tau*src.(k) + (1.0 - tau)*tgt.(k); end
end
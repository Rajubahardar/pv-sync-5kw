function res = sim_5kw_emt_p2(p, SCR, XR, mode, fault_type, frt_on, Qstep_val, droop_always, hard_pwm)
if nargin < 9, hard_pwm = false; end
Ts = p.Ts; N = round(p.StopT / Ts);
Zb = p.Zb; Zg = Zb / SCR;
R_line = Zg / sqrt(1 + XR^2);
L_line = (R_line * XR) / p.wn;
Lg_tot = p.Lg + L_line; Rg_tot = p.Rg + R_line;

% Per-phase LCL state-space: x = [i_s; i_g; v_c] (A-stable Trapezoidal)
A = [-(p.Rs+p.Rc)/p.Ls,     p.Rc/p.Ls,               -1/p.Ls;
      p.Rc/Lg_tot,         -(Rg_tot+p.Rc)/Lg_tot,     1/Lg_tot;
      1/p.Cf,              -1/p.Cf,                   0];
B1 = [1/p.Ls; 0; 0];
B2 = [0; -1/Lg_tot; 0];
M_inv = inv(eye(3) - 0.5*Ts*A);
Ad  = M_inv * (eye(3) + 0.5*Ts*A);
Bd1 = M_inv * (Ts * B1);
Bd2 = M_inv * (Ts * B2);

% Pre-sync virtual impedance
Lv = 10*p.Lg; Rv = 10*p.Rg; i_v = zeros(1,3);

% States
X = zeros(3,3);
theta = -0.12;             % Deliberate initial phase mismatch for PLL-less sync
w = p.wn; Mfif = p.Mfif0;
V_pv = 595.0; I_b = 0.0; V_dc = p.Vdc_ref; int_dc = 0.0;
i_gf = zeros(1,3); k_mag = 1.0; frt_latched = false; t_frt_clear = 0.0; t_frt_lockout = 0.0; Rvi_f = 0.0; v_pcc_f = p.Vr; P_act_lp = 0.0;
f_lp = p.fn; P_lp = 0.0; Q_lp = 0.0;
J_adp = p.J0; Dp_adp = p.Dp0;
v_inv_prev = zeros(1,3); vg_prev = zeros(1,3);

% TD3 200 Hz state
dt_rl = 5e-3; rl_sub = round(dt_rl / Ts);
f_prev_rl = p.fn; J_sc_prev = 1.0; Dp_sc_prev = 1.0;
sin_off = [0, -2*pi/3, 2*pi/3];

% Downsampled trace logging (every 1 ms = 6001 points)
log_sub = round(1e-3 / Ts);
n_log = floor(N / log_sub) + 1;
t_log = zeros(n_log,1); f_log = zeros(n_log,1); P_log = zeros(n_log,1);
Q_log = zeros(n_log,1); Vdc_log = zeros(n_log,1); J_log = zeros(n_log,1);
Dp_log = zeros(n_log,1); Ipk_log = zeros(n_log,1); Vpu_log = zeros(n_log,1);
ia_log = zeros(n_log,1); ib_log = zeros(n_log,1); ic_log = zeros(n_log,1);
li = 0;

% Full-rate 10-cycle steady-state FFT window: t in [2.80, 3.00) s (P=4kW, Q=0)
k_fft_s = round(2.80 / Ts) + 1; k_fft_e = round(3.00 / Ts);
n_fft = k_fft_e - k_fft_s + 1;
ig_fft = zeros(n_fft,1); vp_fft = zeros(n_fft,1);

% Full-rate 5-cycle CM driver capture: t in [2.80, 2.90) s
k_cm_e = round(2.90 / Ts);
n_cm = k_cm_e - k_fft_s + 1;
sw_cm = zeros(n_cm,3); is_cm = zeros(n_cm,3);

% KPI accumulators (t >= 1.05 s)
max_df = 0; min_f = 1e9; max_rocof = 0; sum_df2 = 0;
max_dVdc = 0; sum_dVdc2 = 0; sum_dP2 = 0; n_kpi = 0;
f_prev_k = p.fn; I_fault_pk = 0; Vpcc_ss_sum = 0; n_vss = 0;
t_flt_s = 5.0; t_flt_e = 5.3;

for k = 1:N
    t = (k-1)*Ts;
    % Event Schedule
    P_set = p.Pstep * double(t >= 2.0);
    Q_set = Qstep_val * double(t >= 3.0);
    en_Q  = double(droop_always || t >= 4.0);
    G_irr = 1000.0 - 200.0 * double(t >= 4.5);

    % Grid voltage (3 independent sources -> TRUE asymmetric SLG fault!)
    sag = [1.0, 1.0, 1.0];
    if t >= t_flt_s && t < t_flt_e
        if startsWith(fault_type, 'slg')
            sag(1) = 1.0 - str2double(fault_type(4:end))/100.0;
        elseif startsWith(fault_type, 'lvrt')
            sag(:) = 1.0 - str2double(fault_type(5:end))/100.0;
        else
            sag(:) = 0.95; % -5% normal grid sag
        end
    end
    vg_raw = p.Vr * sag .* sin(p.wn * t + sin_off);
    vg = vg_raw - mean(vg_raw); % 3-wire differential-mode consistency (matches v_inv)
    vm_g = sqrt((2/3) * (vg(1)^2 + vg(2)^2 + vg(3)^2));

    s_th = sin(theta + sin_off);
    c_th = cos(theta + sin_off);
    e_base = w * Mfif * s_th;

    if t < 1.0
        % PLL-less self-synchronization (virtual impedance, breaker open)
        i_v = (Lv * i_v + Ts * (e_base - vg)) / (Lv + Ts * Rv);
        i_ctrl = i_v;
        vm = vm_g;
        Te = Mfif * (i_ctrl(1)*s_th(1) + i_ctrl(2)*s_th(2) + i_ctrl(3)*s_th(3));
        Q_inst = -w * Mfif * (i_ctrl(1)*c_th(1) + i_ctrl(2)*c_th(2) + i_ctrl(3)*c_th(3));
        P_inst = w * Te;
        Q_err = -Q_inst + p.Dq * (vm_g - w * Mfif);
        i_s = [0 0 0]; i_g = [0 0 0]; v_pcc = vg;
        sw = [0 0 0];
    else
        i_s = X(1,:); i_g = X(2,:); v_c = X(3,:);
        v_pcc = v_c + p.Rc * (i_s - i_g);
        vm = sqrt((2/3) * (v_pcc(1)^2 + v_pcc(2)^2 + v_pcc(3)^2));
        Te = Mfif * (i_s(1)*s_th(1) + i_s(2)*s_th(2) + i_s(3)*s_th(3));
        P_inst = w * Te;
        Q_inst = -w * Mfif * (i_s(1)*c_th(1) + i_s(2)*c_th(2) + i_s(3)*c_th(3));
        Q_err = (Q_set - Q_inst) + en_Q * p.Dq * (p.Vr - v_pcc_f);
    end
    v_pcc_f = v_pcc_f + (Ts / 0.002) * (vm - v_pcc_f);

    % Adaptive supervisor (200 Hz update for TD3, continuous for Analytical)
    f_now = w / (2*pi);
    if t >= 1.0
        if strcmp(mode, 'fixed')
            J_adp = p.J0; Dp_adp = p.Dp0;
        elseif strcmp(mode, 'adaptive')
            df_abs = abs(f_now - p.fn);
            dP_pu  = abs(P_set - P_lp) / p.Pn;
            J_tgt  = p.J0 * (1.0 + min(4.0, 12.0*df_abs + 1.5*dP_pu));
            Dp_tgt = p.Dp0 * (1.0 + min(2.5, 6.0*df_abs + 1.0*dP_pu));
            J_adp  = J_adp  + (Ts / 0.04) * (J_tgt  - J_adp);
            Dp_adp = Dp_adp + (Ts / 0.04) * (Dp_tgt - Dp_adp);
        elseif mod(k-1, rl_sub) == 0
            dw_pu   = (f_now - p.fn) / p.fn;
            rc_pu   = min(2.0, max(-2.0, ((f_now - f_prev_rl)/dt_rl) / 10.0));
            dP_pu   = (P_set - P_lp) / p.Pn;
            dV_pu   = (p.Vr - vm) / p.Vr;
            dVdc_pu = (V_dc - p.Vdc_ref) / p.Vdc_ref;
            pv_m    = min(1.5, max(-0.5, (p.P_mpp0*(G_irr/1000.0) - P_lp) / p.Pn));
            obs = [dw_pu; rc_pu; dP_pu; dV_pu; dVdc_pu; pv_m; ...
                   (J_sc_prev - 1.0)/5.0; (Dp_sc_prev - 1.0)/2.5];
            a = td3_actor_forward(obs, p.W);
            if a(1) >= 0, J_sc = 1.0 + 5.0*a(1); else, J_sc = 1.0 + 0.75*a(1); end
            if a(2) >= 0, Dp_sc = 1.0 + 2.5*a(2); else, Dp_sc = 1.0 + 0.50*a(2); end
            if strcmp(mode, 'td3_shield')
                % DC-Shield: gracefully attenuate excess inertia when |dVdc| > 2.5%
                dv_abs = abs(dVdc_pu);
                if dv_abs > 0.025 && J_sc > 1.0
                    gamma = max(0.0, 1.0 - (dv_abs - 0.025) / 0.05);
                    J_sc = 1.0 + gamma * (J_sc - 1.0);
                end
            end
            J_adp  = J_sc * p.J0;
            Dp_adp = Dp_sc * p.Dp0;
            f_prev_rl = f_now; J_sc_prev = J_sc; Dp_sc_prev = Dp_sc;
        end
    end

    % LCL-Safe Passivity-Guaranteed Virtual-Impedance FRT Guard (t >= 1.05 s)
    i_gf = i_gf + (Ts / 1.0e-3) * (i_g - i_gf);
    frt_active = false;
    if t >= 1.05 && frt_on
        dv_sag = max(0.0, p.Vr - vm);
        if ~frt_latched
            if dv_sag > 0.10*p.Vr || (t_frt_lockout <= 0.0 && dv_sag > 0.06*p.Vr && max(abs(i_gf)) > 1.60*p.Ib_pk)
                frt_latched = true;
                t_frt_clear = 0.0;
            else
                t_frt_lockout = max(0.0, t_frt_lockout - Ts);
            end
        else
            % 15 ms hold spans 1.5 cycles of 100 Hz SLG ripple before releasing
            if dv_sag < 0.08*p.Vr
                t_frt_clear = t_frt_clear + Ts;
                if t_frt_clear >= 20e-3
                    frt_latched = false; t_frt_lockout = 60e-3;
                end
            else
                t_frt_clear = 0.0;
            end
        end
        frt_active = frt_latched;
        if frt_active
            km_tgt  = 1.0;
            Rvi_tgt = 6.0;
        else
            km_tgt  = 1.0;
            Rvi_tgt = 0.0;
        end
        tau_rv = 0.15e-3; if Rvi_tgt < Rvi_f, tau_rv = 25e-3; end
        k_mag = k_mag + (Ts / 1e-3) * (km_tgt - k_mag);
        Rvi_f = Rvi_f + (Ts / tau_rv) * (Rvi_tgt - Rvi_f);
    end

    % Swing & Exciter integration (matched electrical/mechanical scaling during FRT)
    if frt_active
        v_sc      = min(1.0, max(0.2, vm / p.Vr));
        P_ref_eff = P_set * v_sc;
        Te_eff    = min(1.5*p.Pn/p.wn, max(-1.5*p.Pn/p.wn, P_act_lp / max(w, 1.0)));
    else
        P_ref_eff = P_set;
        Te_eff    = Te;
    end
    Tm = P_ref_eff / p.wn;
    w = min(p.w_max, max(p.w_min, w + Ts * ((Tm - Te_eff - Dp_adp*(w - p.wn)) / J_adp)));
    theta = theta + Ts * w;
    if theta >= 2*pi, theta = theta - 2*pi; end
    if ~frt_active
        Mfif = min(p.Mf_max, max(p.Mf_min, Mfif + Ts * (Q_err / p.K_exc)));
    end
    e_ref = w * Mfif * s_th;
    if t >= 1.05 && frt_on
        e_ref = k_mag * e_ref - Rvi_f * i_gf;
        % 1.25 pu active FRT clamp; 1.55 pu safety backup outside FRT (no re-latch)
        I_lim_frt = (1.25 + 0.30 * (1.0 - min(1.0, Rvi_f / 6.0))) * p.Ib_pk;
        v_pcc_dm = v_pcc - mean(v_pcc);
        for ph = 1:3
            if abs(i_s(ph)) > I_lim_frt
                e_ref(ph) = v_pcc_dm(ph) - 30.0 * (i_s(ph) - sign(i_s(ph)) * I_lim_frt);
            end
        end
    end

    % 15 kHz Carrier-Based 2-Level IGBT SPWM (exact integer 40-slot sub-step PWM)
    if t >= 1.0
        slot = mod(k - 1, 40);
        u0 = slot / 40.0;
        u1 = (slot + 1) / 40.0;
        if slot < 20
            lo = 1.0 - 4.0 * u1; hi = 1.0 - 4.0 * u0; tri_hard = hi;
        else
            lo = 4.0 * u0 - 3.0; hi = 4.0 * u1 - 3.0; tri_hard = lo;
        end
        m_abc = min(1.0, max(-1.0, e_ref / max(0.5*V_dc, 50.0)));
        sw_hard = 2.0 * double(m_abc >= tri_hard) - 1.0; % Hard 15 kHz edges for CM Test 4
        frac = min(1.0, max(0.0, (m_abc - lo) / (hi - lo)));
        sw = 2.0 * frac - 1.0; % Exact cell-average duty (zero quantization, P_dc == P_ac)
        v_pole = 0.5 * V_dc * sw;
        v_inv = v_pole - (v_pole(1)+v_pole(2)+v_pole(3))/3.0;
        if hard_pwm
            Nsw_hp = round(1.0 / (p.Ts * p.fsw));
            u_hp   = (mod(k - 1, Nsw_hp) + 0.5) / Nsw_hp;
            tri_hp = 2.0 * abs(2.0 * u_hp - 1.0) - 1.0;
            m_hp   = min(1.0, max(-1.0, e_ref / max(0.5 * V_dc, 50.0)));
            sw_hp  = 2.0 * double(m_hp >= tri_hp) - 1.0;
            vp_hp  = 0.5 * V_dc * sw_hp;
            v_inv  = vp_hp - (vp_hp(1) + vp_hp(2) + vp_hp(3)) / 3.0;
        end
        v_inv_mid = 0.5*(v_inv + v_inv_prev);
        vg_mid    = 0.5*(vg + vg_prev);
        X = Ad * X + Bd1 * v_inv_mid + Bd2 * vg_mid;
        v_inv_prev = v_inv; vg_prev = vg;

        % PV Array + Cascaded Boost + Split DC-Link
        i_dc_inv = 0.5*((sw(1)+1)*i_s(1) + (sw(2)+1)*i_s(2) + (sw(3)+1)*i_s(3));
        if hard_pwm
            i_dc_inv = 0.5*((sw_hp(1)+1)*i_s(1) + (sw_hp(2)+1)*i_s(2) + (sw_hp(3)+1)*i_s(3));
        end
        P_act_lp = P_act_lp + (Ts / 0.005) * (i_dc_inv * V_dc - P_act_lp);
        I_ph = p.I_sc * (G_irr / 1000.0);
        I_pv = max(0.0, I_ph - p.I0 * (exp(min(V_pv/p.Vth, 30.0)) - 1.0));
        err_dc = p.Vdc_ref - V_dc;
        % PASS2B_COND_INT_AW: Conditional-integration anti-windup (both rails)
        P_max_dc = 1.03 * p.P_mpp0 * (G_irr / 1000.0);
        P_unsat  = P_act_lp + p.Kp_dc * err_dc + p.Ki_dc * int_dc;
        sat_hi   = (P_unsat >= P_max_dc) && (err_dc > 0);
        sat_lo   = (P_unsat <= 0.0)      && (err_dc < 0);
        if ~(sat_hi || sat_lo)
            int_dc = min(15.0, max(-15.0, int_dc + Ts * err_dc));
        end
        P_req  = min(P_max_dc, max(0.0, P_act_lp + p.Kp_dc * err_dc + p.Ki_dc * int_dc));
        Ib_ref = min(1.02*I_ph, max(0.0, P_req / max(V_pv, 100.0)));
        d_ff   = 1.0 - V_pv / max(V_dc, V_pv + 10.0);
        d_b    = min(0.85, max(0.0, d_ff + p.Kp_i*(Ib_ref - I_b)/max(V_dc, 100.0)));
        V_pv = min(610.0, max(100.0, V_pv + Ts*(I_pv - I_b)/p.C_pv));
        I_b  = max(0.0, I_b + Ts*(V_pv - p.R_b*I_b - (1.0 - d_b)*V_dc)/p.L_b);
        i_chop = 0.0;
        if V_dc > 1.05*p.Vdc_ref
            i_chop = (V_dc - 1.05*p.Vdc_ref) / 2.0;
        end
        V_dc = min(1200.0, max(200.0, V_dc + Ts*((1.0 - d_b)*I_b - i_dc_inv - V_dc/p.R_bleed - i_chop)/p.C_dc));
    end

    % Filters
    f_lp = f_lp + (Ts / 0.005) * (f_now - f_lp);
    P_lp = P_lp + (Ts / 0.010) * (P_inst - P_lp);
    Q_lp = Q_lp + (Ts / 0.010) * (Q_inst - Q_lp);

    % Capture full-rate FFT & CM buffers
    if k >= k_fft_s && k <= k_fft_e
        idx = k - k_fft_s + 1;
        ig_fft(idx) = i_g(1); vp_fft(idx) = v_pcc(1);
        if k <= k_cm_e
            sw_cm(idx,:) = sw_hard; is_cm(idx,:) = i_s;
        end
    end

    % KPIs (t >= 1.05 s)
    if t >= 1.05
        df = abs(f_now - p.fn);
        max_df = max(max_df, df);
        min_f  = min(min_f, f_now);
        dVdc   = V_dc - p.Vdc_ref;
        max_dVdc = max(max_dVdc, abs(dVdc));
        sum_df2   = sum_df2 + (f_now - p.fn)^2;
        sum_dVdc2 = sum_dVdc2 + dVdc^2;
        sum_dP2   = sum_dP2 + (P_lp - P_set)^2;
        n_kpi = n_kpi + 1;
        if mod(k-1, rl_sub) == 0
            rc_now = abs(f_now - f_prev_k) / dt_rl;
            max_rocof = max(max_rocof, rc_now);
            f_prev_k = f_now;
        end
        if t >= t_flt_s && t < t_flt_e
            I_fault_pk = max(I_fault_pk, max(abs(i_g)));
        end
        if t >= 2.80 && t < 3.00
            Vpcc_ss_sum = Vpcc_ss_sum + vm/p.Vr;
            n_vss = n_vss + 1;
        end
    end

    if mod(k-1, log_sub) == 0
        li = li + 1;
        t_log(li) = t; f_log(li) = f_now; P_log(li) = P_lp; Q_log(li) = Q_lp;
        Vdc_log(li) = V_dc; J_log(li) = J_adp; Dp_log(li) = Dp_adp;
        Ipk_log(li) = max(abs(i_g)); Vpu_log(li) = vm/p.Vr;
        ia_log(li) = i_g(1); ib_log(li) = i_g(2); ic_log(li) = i_g(3);
    end
end

[thdi50, thdi_all, I1_pk, freqs_i, mag_i] = calc_fft_thd(ig_fft, 1/Ts, p.fn);
[thdv50, thdv_all, V1_pk, freqs_v, mag_v] = calc_fft_thd(vp_fft, 1/Ts, p.fn);

res.t = t_log(1:li); res.f = f_log(1:li); res.P = P_log(1:li); res.Q = Q_log(1:li);
res.Vdc = Vdc_log(1:li); res.J = J_log(1:li); res.Dp = Dp_log(1:li);
res.Ipk = Ipk_log(1:li); res.Vpu = Vpu_log(1:li);
res.ia = ia_log(1:li); res.ib = ib_log(1:li); res.ic = ic_log(1:li);
res.Vpcc_ss_pu = Vpcc_ss_sum / max(1, n_vss);
res.fft.freqs_i = freqs_i; res.fft.mag_i = mag_i; res.fft.I1 = I1_pk;
res.fft.freqs_v = freqs_v; res.fft.mag_v = mag_v; res.fft.V1 = V1_pk;
res.fft.ig_ss = ig_fft; res.fft.vp_ss = vp_fft; res.fft.Ts = Ts;
res.cm_sw = sw_cm; res.cm_is = is_cm;
res.kpi = struct( ...
    'Max_df_Hz', max_df, ...
    'Freq_Nadir_Hz', min_f, ...
    'Max_RoCoF_Hz_s', max_rocof, ...
    'Freq_RMSE_Hz', sqrt(sum_df2 / max(1,n_kpi)), ...
    'Max_dVdc_V', max_dVdc, ...
    'Vdc_RMSE_V', sqrt(sum_dVdc2 / max(1,n_kpi)), ...
    'P_RMSE_W', sqrt(sum_dP2 / max(1,n_kpi)), ...
    'THD_V_50_pct', thdv50, ...
    'THD_I_50_pct', thdi50, ...
    'THD_I_wb_pct', thdi_all, ...
    'THD_V_wb_pct', thdv_all, ...
    'I_fault_pk_A', I_fault_pk);
end

function a = td3_actor_forward(obs, W)
z1  = W.net_0_weight * obs + W.net_0_bias(:);
mu1 = mean(z1); v1 = mean((z1 - mu1).^2);
ln1 = ((z1 - mu1) ./ sqrt(v1 + 1e-5)) .* W.net_1_weight(:) + W.net_1_bias(:);
h1  = ln1 ./ (1.0 + exp(-ln1));
z2  = W.net_3_weight * h1 + W.net_3_bias(:);
mu2 = mean(z2); v2 = mean((z2 - mu2).^2);
ln2 = ((z2 - mu2) ./ sqrt(v2 + 1e-5)) .* W.net_4_weight(:) + W.net_4_bias(:);
h2  = ln2 ./ (1.0 + exp(-ln2));
a   = tanh(W.net_6_weight * h2 + W.net_6_bias(:));
end

function [thd50, thd_wb, m1, freqs, mag_norm] = calc_fft_thd(sig, fs, f0)
x = sig(:) - mean(sig);
N = numel(x);
Y = abs(fft(x)) / (N/2);
Y = Y(1:floor(N/2)+1);
freqs = (0:floor(N/2))' * (fs / N);
i1 = round(f0 / (freqs(2) - freqs(1))) + 1;
m1 = Y(i1);
h_idx = i1 + (1:49) * (i1 - 1);
h_idx = h_idx(h_idx <= numel(Y));
thd50  = 100 * sqrt(sum(Y(h_idx).^2)) / max(m1, 1e-9);
all_e  = max(0, sum(Y(2:end).^2) - m1^2);
thd_wb = 100 * sqrt(all_e) / max(m1, 1e-9);
mag_norm = 100 * Y / max(m1, 1e-9);
end

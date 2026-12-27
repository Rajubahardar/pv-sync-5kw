function run_pass1_audit_and_fix()
clc;
cd(fileparts(mfilename('fullpath')));
fprintf('=================================================================\n');
fprintf('  PASS 1 AUDIT & HARD-PWM h=37 QUANTIZATION FIX\n');
fprintf('=================================================================\n');

%% 1. Load System Parameters & TD3 Weights
wfile = 'td3_5kw_native_best_weights.mat';
assert(isfile(wfile), 'Missing %s in current folder', wfile);
W = load(wfile);

p.Pn      = 5000.0;
p.Vn_LL   = 400.0;
p.fn      = 50.0;
p.wn      = 2*pi*p.fn;
p.Vr      = sqrt(2)*p.Vn_LL/sqrt(3);
p.Vdc_ref = 750.0;
p.fsw     = 15000.0;
p.Zb      = p.Vn_LL^2 / p.Pn;
p.Ib_rms  = p.Pn / (sqrt(3)*p.Vn_LL);
p.Ib_pk   = sqrt(2)*p.Ib_rms;

% LCL Filter
p.Ls = 3.6e-3; p.Rs = 0.09;
p.Lg = 1.8e-3; p.Rg = 0.06;
p.Cf = 4.7e-6; p.Rc = 5.3;

% Synchronverter Core
p.Dp0    = p.Pn / (p.wn^2 * 0.005);
p.tau_f  = 0.020;
p.J0     = p.Dp0 * p.tau_f;
p.Dq     = p.Pn / (0.05 * p.Vr);
p.tau_v  = 0.030;
p.K_exc  = p.wn * p.Dq * p.tau_v;
p.Mfif0  = p.Vr / p.wn;
p.w_min  = 2*pi*47.5; p.w_max = 2*pi*52.5;
p.Mf_min = 0.2*p.Mfif0; p.Mf_max = 2.5*p.Mfif0;

% PV & Boost
p.V_oc   = 600.0; p.I_sc = 12.9; p.V_mpp = 500.0; p.I_mpp = 12.0;
p.Vth    = (p.V_mpp - p.V_oc) / log((p.I_sc - p.I_mpp) / p.I_sc);
p.I0     = p.I_sc / (exp(p.V_oc / p.Vth) - 1.0);
p.P_mpp0 = p.V_mpp * p.I_mpp;
p.C_pv   = 470e-6; p.L_b = 5.0e-3; p.R_b = 0.15;
p.C_dc   = 1100e-6; p.R_bleed = 10000.0;
p.Kp_dc  = 40.0; p.Ki_dc = 400.0; p.Kp_i = 8.0;
p.Pstep  = 4000.0;
p.W      = W;

%% ========================================================================
%  AUDIT 1: HARD 15 kHz PWM FFT AT Nsw = 400 (Ts = 166.7 ns)
% =========================================================================
fprintf('\n--- AUDIT 1: HARD 15 kHz PWM FFT (Nsw=400, Ts=166.7 ns, P=4 kW, Q=0) ---\n');
tic;
fft_fine = run_fine_hardpwm_fft(p, 20.0, 10.0, 400);
fprintf('Simulation completed in %.2f s\n', toc);

% IEEE 519-2022 compliance check (% of rated demand current I_L_pk = 10.2062 A)
N = numel(fft_fine.ig_ss);
fs = 1.0 / fft_fine.Ts;
Y_i = abs(fft(fft_fine.ig_ss)) * 2.0 / N;
Y_v = abs(fft(fft_fine.vp_ss)) * 2.0 / N;
f_ax = (0:floor(N/2))' * (fs / N);
Y_i = Y_i(1:numel(f_ax));
Y_v = Y_v(1:numel(f_ax));

[~, i1] = min(abs(f_ax - p.fn));
I1_pk = Y_i(i1);
V1_pk = Y_v(i1);

h_orders = (2:50)';
Ih_pk = zeros(size(h_orders));
Vh_pk = zeros(size(h_orders));
for idx = 1:numel(h_orders)
    [~, bi] = min(abs(f_ax - h_orders(idx)*p.fn));
    Ih_pk(idx) = Y_i(bi);
    Vh_pk(idx) = Y_v(bi);
end

Ih_pct_IL = 100.0 * Ih_pk / p.Ib_pk;
Ih_pct_I1 = 100.0 * Ih_pk / I1_pk;
TDD_I     = sqrt(sum(Ih_pct_IL.^2));
THDI_50   = sqrt(sum(Ih_pct_I1.^2));
THDV_50   = 100.0 * sqrt(sum(Vh_pk.^2)) / V1_pk;

% Wideband (all frequencies > 75 Hz up to Nyquist)
wb_mask = f_ax >= 75.0;
THDI_wb = 100.0 * sqrt(sum(Y_i(wb_mask).^2)) / I1_pk;
THDV_wb = 100.0 * sqrt(sum(Y_v(wb_mask).^2)) / V1_pk;

fprintf('I1_pk = %.4f A (%.2f%% of I_L = %.4f A) | V1_pk = %.2f V\n', ...
    I1_pk, 100*I1_pk/p.Ib_pk, p.Ib_pk, V1_pk);
fprintf('TDD_I (h<=50, %% of I_L)  = %.4f%%  (IEEE 519 limit <= 5.0%%)\n', TDD_I);
fprintf('THD_I,50 (%% of I1)       = %.4f%%\n', THDI_50);
fprintf('THD_V,50 (%% of V1)       = %.4f%%  (IEEE 519 limit <= 8.0%%)\n', THDV_50);
fprintf('THD_I,wb (incl. 15 kHz)  = %.4f%%\n', THDI_wb);
fprintf('THD_V,wb (incl. 15 kHz)  = %.4f%%\n', THDV_wb);
fprintf('h = 37 (1850 Hz)         = %.4f%% of I_L  (was 0.630%% at Nsw=40)\n', Ih_pct_IL(h_orders == 37));

% Check every IEEE 519-2022 individual odd-harmonic bracket (Isc/IL < 20)
brackets = {
    'h < 11 (odd)',       [3 5 7 9],               4.0;
    '11 <= h < 17 (odd)', [11 13 15],              2.0;
    '17 <= h < 23 (odd)', [17 19 21],              1.5;
    '23 <= h < 35 (odd)', [23 25 27 29 31 33],     0.6;
    '35 <= h <= 50 (odd)',[35 37 39 41 43 45 47 49], 0.3; % strict Table 2 odd limit
    '35 <= h <= 50 (all)',35:50,                   0.5;
};
fprintf('\nIEEE 519-2022 Bracket Audit (%% of I_L):\n');
for b = 1:size(brackets, 1)
    hs = brackets{b, 2};
    lim = brackets{b, 3};
    vals = Ih_pct_IL(ismember(h_orders, hs));
    [mx, mi] = max(vals);
    status = 'PASS'; if mx > lim, status = 'FAIL'; end
    fprintf('  %-20s : max = %.4f%% at h=%2d | limit <= %.2f%% | [%s]\n', ...
        brackets{b,1}, mx, hs(mi), lim, status);
end

%% ========================================================================
%  AUDIT 2: CONTINUOUS-TIME PASSIVITY (POSITIVE-REAL / KYP) & LPF EXACTNESS
% =========================================================================
fprintf('\n--- AUDIT 2: LCL + LPF-VI PASSIVITY (Re{Y_out(jw)} > 0) ---\n');
f_res_unl = (1/(2*pi)) * sqrt((p.Ls + p.Lg) / (p.Ls * p.Lg * p.Cf));
Zg_20 = p.Zb / 20.0; Rg_20 = Zg_20 / sqrt(1 + 10^2); Lg_20 = (Rg_20*10) / p.wn;
f_res_scr20 = (1/(2*pi)) * sqrt((p.Ls + p.Lg + Lg_20) / (p.Ls * (p.Lg + Lg_20) * p.Cf));
tau_i = 1.0e-3;
fc_lpf = 1.0 / (2*pi*tau_i);
att_dB = 20*log10(sqrt(1 + (2*pi*f_res_unl*tau_i)^2));
fprintf('Unloaded LCL f_res = %.2f Hz | Loaded (SCR=20) f_res = %.2f Hz\n', f_res_unl, f_res_scr20);
fprintf('LPF (tau_i=1 ms): f_c = %.2f Hz | Attenuation at f_res = %.3f dB\n', fc_lpf, att_dB);

w_vec = 2*pi*logspace(-1, 5, 20000);
s_vec = 1j * w_vec;
Z1 = p.Rs + s_vec * p.Ls;
Z2 = p.Rg + s_vec * p.Lg;
Zc = p.Rc + 1.0 ./ (s_vec * p.Cf);

Rvi_list = [0, 5, 10, 15, 20, 25, 27.5, 30, 45];
fprintf('\nRvi (Ohm) | Raw-VI min Re{Y} (S) @ f_Hz     | LPF-VI min Re{Y} (S) @ f_Hz\n');
fprintf('--------------------------------------------------------------------------\n');
for Rvi = Rvi_list
    % Output admittance Y_out(s) = -i_g(s)/v_g(s) with e_ref = -Rvi * H(s) * i_g
    % Z_out(s) = Z2 + (Zc*(Z1 + Rvi*H)) / (Z1 + Zc) -> Y_out = 1 / Z_out
    Zout_raw = Z2 + (Zc .* (Z1 + Rvi)) ./ (Z1 + Zc);
    Yout_raw = 1.0 ./ Zout_raw;
    [minYr, ir] = min(real(Yout_raw));

    H_lpf = 1.0 ./ (1.0 + s_vec * tau_i);
    Zout_lpf = Z2 + (Zc .* (Z1 + Rvi * H_lpf)) ./ (Z1 + Zc);
    Yout_lpf = 1.0 ./ Zout_lpf;
    [minYl, il] = min(real(Yout_lpf));

    fprintf('%8.1f  | %+11.4e @ %8.1f Hz | %+11.4e @ %8.1f Hz\n', ...
        Rvi, minYr, w_vec(ir)/(2*pi), minYl, w_vec(il)/(2*pi));
end

%% ========================================================================
%  AUDIT 3: TD3 WEIGHTS & TRAINING METADATA AUDIT
% =========================================================================
fprintf('\n--- AUDIT 3: TD3 WEIGHTS & ARCHITECTURE AUDIT ---\n');
fn_w = fieldnames(W);
n_params = 0;
for k = 1:numel(fn_w)
    val = W.(fn_w{k});
    if isnumeric(val) && (startsWith(fn_w{k}, 'net_') || startsWith(fn_w{k}, 'W') || startsWith(fn_w{k}, 'b') || startsWith(fn_w{k}, 'ln'))
        n_params = n_params + numel(val);
        fprintf('  %-20s : size = [%s]\n', fn_w{k}, num2str(size(val)));
    elseif isnumeric(val) && numel(val) <= 5
        fprintf('  [meta] %-14s = %s\n', fn_w{k}, num2str(val(:)'));
    else
        fprintf('  [meta] %-14s : size = [%s] (%s)\n', fn_w{k}, num2str(size(val)), class(val));
    end
end
fprintf('Total countable actor parameters = %d\n', n_params);

%% Save Pass 1 Audit Output
out_mat = fullfile(pwd, 'optionC_5kw_v6', 'pass1_audit_results.mat');
save(out_mat, 'fft_fine', 'TDD_I', 'THDI_50', 'THDV_50', 'THDI_wb', 'THDV_wb', ...
    'h_orders', 'Ih_pct_IL', 'Ih_pct_I1', 'I1_pk', 'V1_pk', '-v7.3');
fprintf('\n[SAVED] %s\n', out_mat);
fprintf('=================================================================\n');
end

%% ========================================================================
%  HELPER: FAST SETTLE (Nsw=40) + FINE HARD-PWM CAPTURE (Nsw=400)
% =========================================================================
function out = run_fine_hardpwm_fft(p, SCR, XR, Nsw_fine)
Zb = p.Zb; Zg = Zb / SCR;
R_line = Zg / sqrt(1 + XR^2);
L_line = (R_line * XR) / p.wn;
Lg_tot = p.Lg + L_line; Rg_tot = p.Rg + R_line;

A = [-(p.Rs+p.Rc)/p.Ls,     p.Rc/p.Ls,               -1/p.Ls;
      p.Rc/Lg_tot,         -(Rg_tot+p.Rc)/Lg_tot,     1/Lg_tot;
      1/p.Cf,              -1/p.Cf,                   0];
B1 = [1/p.Ls; 0; 0];
B2 = [0; -1/Lg_tot; 0];

% Pre-sync & States
Lv = 10*p.Lg; Rv = 10*p.Rg; i_v = zeros(1,3);
X = zeros(3,3); theta = -0.12; w = p.wn; Mfif = p.Mfif0;
V_pv = 595.0; I_b = 0.0; V_dc = p.Vdc_ref; int_dc = 0.0;
P_act_lp = 0.0; P_lp = 0.0; Q_lp = 0.0; v_pcc_f = p.Vr;
J_adp = p.J0; Dp_adp = p.Dp0;
v_inv_prev = zeros(1,3); vg_prev = zeros(1,3);
dt_rl = 5e-3; f_prev_rl = p.fn; J_sc_prev = 1.0; Dp_sc_prev = 1.0;
t_next_rl = 1.0;
sin_off = [0, -2*pi/3, 2*pi/3];

% Phase 1: t in [0, 2.75) s at Nsw=40 cell-average (fast settle)
% Phase 2: t in [2.75, 3.00) s at Nsw=Nsw_fine true hard-switched 15 kHz PWM
phases = [
    struct('t0', 0.00, 't1', 2.75, 'Nsw', 40,       'hard', false);
    struct('t0', 2.75, 't1', 3.00, 'Nsw', Nsw_fine, 'hard', true)
];

Ts_fine = 1.0 / (Nsw_fine * p.fsw);
n_fft = round(0.20 / Ts_fine);
ig_fft = zeros(n_fft, 1);
vp_fft = zeros(n_fft, 1);
fft_idx = 0;

for ph_i = 1:2
    Nsw = phases(ph_i).Nsw;
    Ts  = 1.0 / (Nsw * p.fsw);
    N_steps = round((phases(ph_i).t1 - phases(ph_i).t0) / Ts);
    is_hard = phases(ph_i).hard;

    M_inv = inv(eye(3) - 0.5*Ts*A);
    Ad  = M_inv * (eye(3) + 0.5*Ts*A);
    Bd1 = M_inv * (Ts * B1);
    Bd2 = M_inv * (Ts * B2);

    for k = 1:N_steps
        t = phases(ph_i).t0 + (k - 1)*Ts;
        P_set = p.Pstep * double(t >= 2.0);
        Q_set = 0.0;
        en_Q  = 0.0;
        G_irr = 1000.0;

        vg_raw = p.Vr * sin(p.wn * t + sin_off);
        vg = vg_raw - mean(vg_raw);
        vm_g = sqrt((2/3) * sum(vg.^2));

        s_th = sin(theta + sin_off);
        c_th = cos(theta + sin_off);
        e_base = w * Mfif * s_th;

        if t < 1.0
            i_v = (Lv * i_v + Ts * (e_base - vg)) / (Lv + Ts * Rv);
            Te = Mfif * sum(i_v .* s_th);
            Q_inst = -w * Mfif * sum(i_v .* c_th);
            P_inst = w * Te;
            Q_err = -Q_inst + p.Dq * (vm_g - w * Mfif);
            vm = vm_g; i_s = [0 0 0]; i_g = [0 0 0]; v_pcc = vg;
        else
            i_s = X(1,:); i_g = X(2,:); v_c = X(3,:);
            v_pcc = v_c + p.Rc * (i_s - i_g);
            vm = sqrt((2/3) * sum(v_pcc.^2));
            Te = Mfif * sum(i_s .* s_th);
            P_inst = w * Te;
            Q_inst = -w * Mfif * sum(i_s .* c_th);
            Q_err = (Q_set - Q_inst) + en_Q * p.Dq * (p.Vr - v_pcc_f);
        end
        v_pcc_f = v_pcc_f + (Ts / 0.002) * (vm - v_pcc_f);

        f_now = w / (2*pi);
        if t >= t_next_rl - 1e-12
            dw_pu   = (f_now - p.fn) / p.fn;
            rc_pu   = min(2.0, max(-2.0, ((f_now - f_prev_rl)/dt_rl) / 10.0));
            dP_pu   = (P_set - P_lp) / p.Pn;
            dV_pu   = (p.Vr - vm) / p.Vr;
            dVdc_pu = (V_dc - p.Vdc_ref) / p.Vdc_ref;
            pv_m    = min(1.5, max(-0.5, (p.P_mpp0*(G_irr/1000.0) - P_lp) / p.Pn));
            obs = [dw_pu; rc_pu; dP_pu; dV_pu; dVdc_pu; pv_m; ...
                   (J_sc_prev - 1.0)/5.0; (Dp_sc_prev - 1.0)/2.5];
            a = td3_actor_fwd(obs, p.W);
            if a(1) >= 0, J_sc = 1.0 + 5.0*a(1); else, J_sc = 1.0 + 0.75*a(1); end
            if a(2) >= 0, Dp_sc = 1.0 + 2.5*a(2); else, Dp_sc = 1.0 + 0.50*a(2); end
            dv_abs = abs(dVdc_pu);
            if dv_abs > 0.025 && J_sc > 1.0
                gamma = max(0.0, 1.0 - (dv_abs - 0.025) / 0.05);
                J_sc = 1.0 + gamma * (J_sc - 1.0);
            end
            J_adp = J_sc * p.J0; Dp_adp = Dp_sc * p.Dp0;
            f_prev_rl = f_now; J_sc_prev = J_sc; Dp_sc_prev = Dp_sc;
            t_next_rl = t_next_rl + dt_rl;
        end

        Tm = P_set / p.wn;
        w = min(p.w_max, max(p.w_min, w + Ts * ((Tm - Te - Dp_adp*(w - p.wn)) / J_adp)));
        theta = theta + Ts * w;
        if theta >= 2*pi, theta = theta - 2*pi; end
        Mfif = min(p.Mf_max, max(p.Mf_min, Mfif + Ts * (Q_err / p.K_exc)));
        e_ref = w * Mfif * s_th;

        if t >= 1.0
            m_abc = min(1.0, max(-1.0, e_ref / max(0.5*V_dc, 50.0)));
            if ~is_hard
                slot = mod(k - 1, Nsw);
                u0 = slot / Nsw; u1 = (slot + 1) / Nsw;
                if slot < Nsw/2
                    lo = 1.0 - 4.0*u1; hi = 1.0 - 4.0*u0;
                else
                    lo = 4.0*u0 - 3.0; hi = 4.0*u1 - 3.0;
                end
                frac = min(1.0, max(0.0, (m_abc - lo) / (hi - lo)));
                sw = 2.0 * frac - 1.0;
            else
                u_hp = (mod(k - 1, Nsw) + 0.5) / Nsw;
                tri_hp = 2.0 * abs(2.0 * u_hp - 1.0) - 1.0;
                sw = 2.0 * double(m_abc >= tri_hp) - 1.0;
            end
            v_pole = 0.5 * V_dc * sw;
            v_inv  = v_pole - mean(v_pole);

            X = Ad * X + Bd1 * (0.5*(v_inv + v_inv_prev)) + Bd2 * (0.5*(vg + vg_prev));
            v_inv_prev = v_inv; vg_prev = vg;

            i_dc_inv = 0.5 * sum((sw + 1.0) .* i_s);
            P_act_lp = P_act_lp + (Ts / 0.005) * (i_dc_inv * V_dc - P_act_lp);
            I_ph = p.I_sc * (G_irr / 1000.0);
            I_pv = max(0.0, I_ph - p.I0 * (exp(min(V_pv/p.Vth, 30.0)) - 1.0));
            err_dc = p.Vdc_ref - V_dc;
            if ~(V_dc > 1.05*p.Vdc_ref && err_dc < 0)
                int_dc = min(15.0, max(-15.0, int_dc + Ts * err_dc));
            end
            P_req  = min(1.03*p.P_mpp0, max(0.0, P_act_lp + p.Kp_dc*err_dc + p.Ki_dc*int_dc));
            Ib_ref = min(1.02*I_ph, max(0.0, P_req / max(V_pv, 100.0)));
            d_ff   = 1.0 - V_pv / max(V_dc, V_pv + 10.0);
            d_b    = min(0.85, max(0.0, d_ff + p.Kp_i*(Ib_ref - I_b)/max(V_dc, 100.0)));
            V_pv = min(610.0, max(100.0, V_pv + Ts*(I_pv - I_b)/p.C_pv));
            I_b  = max(0.0, I_b + Ts*(V_pv - p.R_b*I_b - (1.0 - d_b)*V_dc)/p.L_b);
            i_chop = 0.0;
            if V_dc > 1.05*p.Vdc_ref, i_chop = (V_dc - 1.05*p.Vdc_ref)/2.0; end
            V_dc = min(1200.0, max(200.0, V_dc + Ts*((1.0 - d_b)*I_b - i_dc_inv - V_dc/p.R_bleed - i_chop)/p.C_dc));
        end

        P_lp = P_lp + (Ts / 0.010) * (P_inst - P_lp);
        Q_lp = Q_lp + (Ts / 0.010) * (Q_inst - Q_lp);

        if is_hard && t >= 2.80 - 1e-12 && fft_idx < n_fft
            fft_idx = fft_idx + 1;
            ig_fft(fft_idx) = i_g(1);
            vp_fft(fft_idx) = v_pcc(1);
        end
    end
end

out.ig_ss = ig_fft(1:fft_idx);
out.vp_ss = vp_fft(1:fft_idx);
out.Ts    = Ts_fine;
end

function a = td3_actor_fwd(obs, W)
z1 = W.net_0_weight * obs + W.net_0_bias(:);
z1 = W.net_1_weight(:) .* ((z1 - mean(z1)) / sqrt(var(z1, 1) + 1e-5)) + W.net_1_bias(:);
h1 = z1 ./ (1.0 + exp(-z1));
z2 = W.net_3_weight * h1 + W.net_3_bias(:);
z2 = W.net_4_weight(:) .* ((z2 - mean(z2)) / sqrt(var(z2, 1) + 1e-5)) + W.net_4_bias(:);
h2 = z2 ./ (1.0 + exp(-z2));
a  = tanh(W.net_6_weight * h2 + W.net_6_bias(:));
end
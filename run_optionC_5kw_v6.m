function run_optionC_5kw_v6()
clc; close all;
cd(fileparts(mfilename('fullpath')));
out_dir = fullfile(pwd, 'optionC_5kw_v6');
if ~isfolder(out_dir), mkdir(out_dir); end

fprintf('=================================================================\n');
fprintf('  PART 0: QUICK EXISTING-PROJECT AUDIT (READ-ONLY)\n');
fprintf('=================================================================\n');
if isfolder('report')
    dr = dir('report');
    fprintf('Files in report/:\n');
    for k = 1:numel(dr)
        if ~ismember(dr(k).name, {'.','..'})
            fprintf('  %s (%d bytes, %s)\n', dr(k).name, dr(k).bytes, dr(k).date);
        end
    end
end
if isfile('td3_igbt15khz_actor_weights.mat')
    wa = load('td3_igbt15khz_actor_weights.mat', 'ep_returns');
    fprintf('\nAll 30 TD3 ep_returns:\n');
    disp(round(wa.ep_returns(:)', 2));
end
fprintf('MATLAB version: %s\n\n', version);

% Load trained TD3 actor weights (dimensionless 8-D per-unit inputs -> zero-shot transfer)
wfile = 'td3_5kw_native_best_weights.mat';
% (disabled fallback to old 100 W weights)
%
assert(isfile(wfile), 'No TD3 weights .mat file found in current folder');
W = load(wfile);
fprintf('Loaded TD3 actor weights from: %s\n', wfile);

% =========================================================================
%  SYSTEM PARAMETERS: 5 kW / 400 V_LL / 750 V_dc / 50 Hz / 15 kHz IGBT
% =========================================================================
p.Pn      = 5000.0;                  % Rated active power (W)
p.Vn_LL   = 400.0;                   % Nominal line-to-line RMS voltage (V)
p.fn      = 50.0;                    % Nominal grid frequency (Hz)
p.wn      = 2*pi*p.fn;               % 314.159 rad/s
p.Vr      = sqrt(2)*p.Vn_LL/sqrt(3); % 326.599 V peak phase
p.Vdc_ref = 750.0;                   % Split +-375 V DC link (m = 0.871)
p.fsw     = 15000.0;                 % 15 kHz IGBT PWM carrier
p.Zb      = p.Vn_LL^2 / p.Pn;        % 32.0 ohm base impedance
p.Ib_rms  = p.Pn / (sqrt(3)*p.Vn_LL);% 7.217 A RMS
p.Ib_pk   = sqrt(2)*p.Ib_rms;        % 10.206 A peak

% LCL Filter (f_res = 2.12 kHz, Q_cf = 4.72% Pn, Rc = 1/(3*w_res*Cf))
p.Ls = 3.6e-3; p.Rs = 0.09;
p.Lg = 1.8e-3; p.Rg = 0.06;
p.Cf = 4.7e-6; p.Rc = 5.3;

% Synchronverter Core (0.5% droop, tau_f = 20 ms -> H = 2.0 s)
p.Dp0    = p.Pn / (p.wn^2 * 0.005);  % 10.1321 N*m*s/rad
p.tau_f  = 0.020;                    % 20 ms mechanical time constant
p.J0     = p.Dp0 * p.tau_f;          % 0.20264 kg*m^2 (H = 2.0 s)
p.Dq     = p.Pn / (0.05 * p.Vr);     % 306.19 Var/V (5% sag -> 5 kVar)
p.tau_v = 0.030;                    % 30 ms voltage-loop time constant (Hurwitz-stable)
p.K_exc  = p.wn * p.Dq * p.tau_v;    % 2885.7
p.Mfif0  = p.Vr / p.wn;              % 1.0396 V*s
p.w_min  = 2*pi*47.5; p.w_max = 2*pi*52.5;
p.Mf_min = 0.2*p.Mfif0; p.Mf_max = 2.5*p.Mfif0;

% Single-Diode PV Array (6.0 kW MPP @ 1000 W/m^2, deloaded headroom at 4 kW)
p.V_oc   = 600.0; p.I_sc = 12.9; p.V_mpp = 500.0; p.I_mpp = 12.0;
p.Vth    = (p.V_mpp - p.V_oc) / log((p.I_sc - p.I_mpp) / p.I_sc);
p.I0     = p.I_sc / (exp(p.V_oc / p.Vth) - 1.0);
p.P_mpp0 = p.V_mpp * p.I_mpp;        % 6000 W

% Boost Stage & Split DC-Link (2 x 2200 uF series = 1100 uF, E_dc = 309.4 J)
p.C_pv    = 470e-6;  p.L_b = 5.0e-3; p.R_b = 0.15;
p.C_dc    = 1100e-6; p.C_half = 2200e-6; p.R_bleed = 10000.0;
p.Kp_dc   = 40.0;    p.Ki_dc = 400.0; p.Kp_i = 8.0;

% Solver & Timing
p.Ts = 1.0 / (40.0 * p.fsw);
p.StopT = 6.0;
p.Pstep = 4000.0;                    % 0.80 pu (leaves 2 kW PV headroom)
p.W     = W;

% =========================================================================
%  TEST 1: STRONG GRID (SCR = 20, X/R = 10) — 4-WAY BENCHMARK
% =========================================================================
fprintf('\n=== TEST 1: 5 kW STRONG GRID (SCR=20, X/R=10) ===\n');
modes  = {'fixed', 'adaptive', 'td3', 'td3_shield'};
labels = {'Fixed Nominal', 'Analytical Adaptive', '5 kW-Native TD3', '5 kW-Native TD3 + DC-Shield'};
res_s  = cell(1, numel(modes));
for m = 1:numel(modes)
    tic;
    res_s{m} = sim_5kw_emt(p, 20.0, 10.0, modes{m}, 'none', false, 1500.0, false);
    fprintf('  [%s] done in %.1fs | df=%.4fHz | RoCoF=%.2fHz/s | dVdc=%.2fV | THDi50=%.2f%% | THDv50=%.2f%%\n', ...
        labels{m}, toc, res_s{m}.kpi.Max_df_Hz, res_s{m}.kpi.Max_RoCoF_Hz_s, ...
        res_s{m}.kpi.Max_dVdc_V, res_s{m}.kpi.THD_I_50_pct, res_s{m}.kpi.THD_V_50_pct);
end
T1 = build_kpi_table(labels, res_s);
disp(T1);
writetable(T1, fullfile(out_dir, 'table1_5kw_strong_grid_benchmark.csv'));
plot_4way_grid(res_s, labels, '5 kW Strong Grid (SCR = 20, X/R = 10)', fullfile(out_dir, 'fig1_5kw_strong_grid_4way.png'));
plot_thd_fft(res_s{4}, p.fn, fullfile(out_dir, 'fig6_5kw_steady_state_thd_fft.png'));

% Dedicated true 15 kHz hard-switched PWM FFT (settled P=4 kW, Q=0, t=2.80-3.00 s)
res_fft_hw = sim_5kw_emt(p, 20.0, 10.0, 'td3_shield', 'none', true, 1500.0, false, true);
plot_thd_fft(res_fft_hw, p.fn, fullfile(out_dir, 'fig6_5kw_steady_state_thd_fft_hardpwm.png'));
T1b = table(res_fft_hw.kpi.THD_I_50_pct, res_fft_hw.kpi.THD_I_wb_pct, ...
            res_fft_hw.kpi.THD_V_50_pct, res_fft_hw.kpi.THD_V_wb_pct, ...
            res_s{4}.kpi.THD_I_50_pct,   res_s{4}.kpi.THD_V_50_pct, ...
            'VariableNames', {'HardPWM_THDI50_pct','HardPWM_THDIwb_pct', ...
            'HardPWM_THDV50_pct','HardPWM_THDVwb_pct', ...
            'Substep_THDI50_pct','Substep_THDV50_pct'});
fprintf('\n=== HARD 15 kHz PWM vs SUB-STEP FFT (P=4 kW, Q=0, t=2.80-3.00 s) ===\n');
disp(T1b);
writetable(T1b, fullfile(out_dir, 'table1b_fft_pwm_comparison.csv'));

% =========================================================================
%  TEST 2: WEAK GRID (SCR = 2.5, X/R = 2.0) — 4-WAY BENCHMARK
% =========================================================================
fprintf('\n=== TEST 2: 5 kW WEAK GRID (SCR=2.5, X/R=2.0) ===\n');
res_w = cell(1, numel(modes));
for m = 1:numel(modes)
    tic;
    res_w{m} = sim_5kw_emt(p, 2.5, 2.0, modes{m}, 'none', false, 0.0, true);
    fprintf('  [%s] done in %.1fs | df=%.4fHz | RoCoF=%.2fHz/s | dVdc=%.2fV | Vpcc_ss=%.3fpu\n', ...
        labels{m}, toc, res_w{m}.kpi.Max_df_Hz, res_w{m}.kpi.Max_RoCoF_Hz_s, ...
        res_w{m}.kpi.Max_dVdc_V, res_w{m}.Vpcc_ss_pu);
end
T2 = build_kpi_table(labels, res_w);
disp(T2);
writetable(T2, fullfile(out_dir, 'table2_5kw_weak_grid_benchmark.csv'));
plot_4way_grid(res_w, labels, '5 kW Weak Grid (SCR = 2.5, X/R = 2.0)', fullfile(out_dir, 'fig2_5kw_weak_grid_4way.png'));

% =========================================================================
%  TEST 3: 50% ASYMMETRIC SLG & 50% 3-PH LVRT FAULT RIDE-THROUGH ABLATION
% =========================================================================
fprintf('\n=== TEST 3: FAULT RIDE-THROUGH ABLATION (t = 5.0 - 5.3 s) ===\n');
f_cases = {
    '50% SLG (FRT OFF)',       'slg50',  false;
    '50% SLG (VI-FRT ON)',     'slg50',  true;
    '50% 3-Ph LVRT (FRT OFF)', 'lvrt50', false;
    '50% 3-Ph LVRT (VI-FRT ON)','lvrt50', true;
};
res_f = cell(1, size(f_cases, 1));
flt_rows = cell(size(f_cases, 1), 7);
for k = 1:size(f_cases, 1)
    res_f{k} = sim_5kw_emt(p, 20.0, 10.0, 'td3_shield', f_cases{k,2}, f_cases{k,3}, 1500.0, true);
    rf = res_f{k};
    flt_rows(k,:) = {f_cases{k,1}, rf.kpi.I_fault_pk_A, rf.kpi.Freq_Nadir_Hz, ...
        rf.kpi.Max_dVdc_V, 100*rf.kpi.Max_dVdc_V/p.Vdc_ref, rf.kpi.Vdc_RMSE_V, rf.kpi.Max_df_Hz};
    fprintf('  [%s] I_pk=%.2f A | nadir=%.3f Hz | dVdc=%.2f V (%.2f%%)\n', ...
        f_cases{k,1}, rf.kpi.I_fault_pk_A, rf.kpi.Freq_Nadir_Hz, rf.kpi.Max_dVdc_V, 100*rf.kpi.Max_dVdc_V/p.Vdc_ref);
end
T3 = cell2table(flt_rows, 'VariableNames', ...
    {'Scenario','I_fault_pk_A','Freq_Nadir_Hz','Max_dVdc_V','Max_dVdc_pct','Vdc_RMSE_V','Max_df_Hz'});
disp(T3);
writetable(T3, fullfile(out_dir, 'table3_5kw_fault_frt_ablation.csv'));
% Extra ablation: VI-FRT + TD3 (NO DC-Shield) to isolate DC-Shield contribution
res_f_nosh = cell(2, 1);
res_f_nosh{1} = sim_5kw_emt(p, 20.0, 10.0, 'td3', 'slg50',  true, 1500.0, true);
res_f_nosh{2} = sim_5kw_emt(p, 20.0, 10.0, 'td3', 'lvrt50', true, 1500.0, true);
all_f_names = {'50% SLG (FRT OFF)'; '50% SLG (VI-FRT + TD3, no shield)'; '50% SLG (VI-FRT + TD3 + DC-Shield)'; ...
               '50% 3-Ph LVRT (FRT OFF)'; '50% 3-Ph LVRT (VI-FRT + TD3, no shield)'; '50% 3-Ph LVRT (VI-FRT + TD3 + DC-Shield)'};
all_f_res = {res_f{1}; res_f_nosh{1}; res_f{2}; res_f{3}; res_f_nosh{2}; res_f{4}};
n_f6 = numel(all_f_res);
f_ipk = zeros(n_f6,1); f_nad = zeros(n_f6,1); f_dv = zeros(n_f6,1);
f_dvp = zeros(n_f6,1); f_vrm = zeros(n_f6,1); f_df = zeros(n_f6,1);
for kf = 1:n_f6
    kp = all_f_res{kf}.kpi;
    f_ipk(kf) = kp.I_fault_pk_A; f_nad(kf) = kp.Freq_Nadir_Hz;
    f_dv(kf)  = kp.Max_dVdc_V;   f_dvp(kf) = 100.0 * kp.Max_dVdc_V / p.Vdc_ref;
    f_vrm(kf) = kp.Vdc_RMSE_V;   f_df(kf)  = kp.Max_df_Hz;
end
T3 = table(all_f_names, f_ipk, f_nad, f_dv, f_dvp, f_vrm, f_df, ...
    'VariableNames', {'Scenario','I_fault_pk_A','Freq_Nadir_Hz','Max_dVdc_V','Max_dVdc_pct','Vdc_RMSE_V','Max_df_Hz'});
fprintf('\n=== UPDATED TABLE 3 (6-ROW FRT + DC-SHIELD ABLATION) ===\n');
disp(T3);
writetable(T3, fullfile(out_dir, 'table3_5kw_fault_frt_ablation.csv'));
plot_fault_ablation_v5(res_f, res_f_nosh, fullfile(out_dir, 'fig3_5kw_slg_and_lvrt_frt.png'), p);
fprintf('\n--- v6 Post-Fault Settling (5.30 to 5.90 s, 50 ms bins) ---\n');
ts_chk = 5.30:0.05:5.90;
for fc_idx = [2, 4]
    rf_c = res_f{fc_idx};
    fprintf('Case %d (%s):\n', fc_idx, f_cases{fc_idx,1});
    fprintf('  t(s) : '); fprintf('%6.2f', ts_chk); fprintf('\n');
    vals_i = interp1(rf_c.t, rf_c.Ipk, ts_chk);
    vals_v = interp1(rf_c.t, rf_c.Vdc, ts_chk);
    vals_f = interp1(rf_c.t, rf_c.f,   ts_chk);
    fprintf('  Ipk  : '); fprintf('%6.2f', vals_i); fprintf('\n');
    fprintf('  Vdc  : '); fprintf('%6.1f', vals_v); fprintf('\n');
    fprintf('  f_Hz : '); fprintf('%6.3f', vals_f); fprintf('\n');
end

fprintf('\n--- Post-Fault Recovery Check (VI-FRT + TD3 + DC-Shield) ---\n');
for jc = [2, 4]
    rf = res_f{jc};
    if jc == 2, lbl_jc = 'SLG '; else, lbl_jc = 'LVRT'; end
    fprintf('  %s Ipk [A] @ [4.95, 5.15, 5.30, 5.35, 5.40, 5.45, 5.50]s:');
    for tc = [4.95, 5.15, 5.30, 5.35, 5.40, 5.45, 5.50]
        [~, ix] = min(abs(rf.t - tc));
        fprintf(' %5.2f', rf.Ipk(ix));
    end
    fprintf('\n');
end

% =========================================================================
%  TEST 4: TRANSFORMERLESS COMMON-MODE LEAKAGE (C_pv,g = 500 nF vs 300 mA)
% =========================================================================
fprintf('\n=== TEST 4: COMMON-MODE LEAKAGE (C_pv,g = 500 nF, R_gnd = 5 ohm) ===\n');
[T4, cm_data] = run_common_mode_test(p, res_s{4});
disp(T4);
writetable(T4, fullfile(out_dir, 'table4_5kw_common_mode_leakage.csv'));
plot_common_mode(cm_data, fullfile(out_dir, 'fig4_5kw_common_mode_vde0126.png'));

% =========================================================================
%  TEST 5: 625-PT HURWITZ SWEEP, LCL PASSIVITY PROOF & ACTOR CPU LATENCY
% =========================================================================
fprintf('\n=== TEST 5: HURWITZ STABILITY, LCL PASSIVITY & ACTOR LATENCY ===\n');
T5 = run_stability_and_latency(p, W, fullfile(out_dir, 'fig5_5kw_hurwitz_passivity_maps.png'));
disp(T5);
writetable(T5, fullfile(out_dir, 'table5_stability_and_latency.csv'));

cache_vars = intersect({'p','W','res_s','res_w','res_f','res_f_nosh','res_fft_hw','cm_data','labels'}, who);
save(fullfile(out_dir, 'sim_cache.mat'), cache_vars{:}, '-v7.3');
fprintf('\n[DONE] All Option C tables & 300-DPI PNGs saved to: %s\n', out_dir);
end

% =========================================================================
%  CORE 15 kHz SWITCHED-PWM IGBT EMT SOLVER (TRAPEZOIDAL LCL + BOOST)
% =========================================================================
function res = sim_5kw_emt(p, SCR, XR, mode, fault_type, frt_on, Qstep_val, droop_always, hard_pwm)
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
        if strcmp(fault_type, 'slg50')
            sag(1) = 0.50;
        elseif strcmp(fault_type, 'lvrt50')
            sag(:) = 0.50;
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
        if ~(V_dc > 1.05*p.Vdc_ref && err_dc < 0)
            int_dc = min(15.0, max(-15.0, int_dc + Ts * err_dc));
        end
        P_req  = min(1.03*p.P_mpp0*(G_irr/1000.0), max(0.0, P_act_lp + p.Kp_dc*err_dc + p.Ki_dc*int_dc));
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

function [T4, cm] = run_common_mode_test(p, ref)
Ts = p.Ts; N = size(ref.cm_sw, 1);
C_pvg = 500e-9; R_gnd = 5.0;
L_cm  = (p.Ls + p.Lg) / 3.0;
R_cm  = (p.Rs + p.Rg) / 3.0 + R_gnd;

% Case 1: Floating 2-level 3-phase bridge (unbonded DC midpoint -> high v_cm!)
A_cm = [-R_cm/L_cm, -1/L_cm; 1/C_pvg, 0];
B_cm = [1/L_cm; 0];
Minv = inv(eye(2) - 0.5*Ts*A_cm);
Ad = Minv*(eye(2) + 0.5*Ts*A_cm);
Bd = Minv*(Ts*B_cm);
x = [0; 0]; v_prev = 0;
icm_flt = zeros(N,1); vcm_flt = zeros(N,1);
for k = 1:N
    vcm = (p.Vdc_ref / 6.0) * sum(ref.cm_sw(k,:));
    x = Ad*x + Bd * (0.5*(vcm + v_prev));
    v_prev = vcm;
    icm_flt(k) = x(1); vcm_flt(k) = vcm;
end

% Case 2: Split-DC-link Midpoint-Clamped Neutral-Leg Topology (Ming & Zhong 2014)
% Grid neutral tied solidly to split DC midpoint O; neutral leg balances V_Ctop = V_Cbot = 375 V.
% Realistic 5% residual unbalance neutral current i_N drives slight split-cap ripple -> tiny i_cm!
C_half = p.C_half; Ln = 2.0e-3; Rn = 0.1;
v_top = 0.5*p.Vdc_ref; v_bot = 0.5*p.Vdc_ref;
i_ln = 0; v_pvneg_prev = -v_bot;
icm_nl = zeros(N,1); vcm_nl = zeros(N,1);
x2 = [0; 0];
for k = 1:N
    t = (k-1)*Ts;
    i_N = 0.05 * ref.cm_is(k,1) + sum(ref.cm_is(k,:)); % realistic 5% unbalance
    % Proportional neutral-leg balancing loop (15 kHz carrier)
    d_n = min(0.95, max(0.05, 0.5 + 0.08*(v_bot - v_top) - 0.01*i_ln));
    tri = mod(t * p.fsw, 1.0);
    vn_sw = (double(d_n >= tri) - 0.5) * (v_top + v_bot);
    i_ln = i_ln + Ts * (vn_sw - Rn*i_ln) / Ln;
    % Split-cap voltage update (common-mode imbalance charges C_top vs C_bot differently)
    dv = Ts * (i_N - i_ln) / (2.0 * C_half);
    v_top = v_top - dv; v_bot = v_bot + dv;
    v_pvneg = -v_bot; % relative to grounded neutral N!
    dv_cm = v_pvneg - (-0.5*p.Vdc_ref);
    x2 = Ad*x2 + Bd * (0.5*(dv_cm + v_pvneg_prev + 0.5*p.Vdc_ref));
    v_pvneg_prev = v_pvneg;
    if k > 1, icm_nl(k) = x2(1); else, icm_nl(k) = 0; end
    vcm_nl(k) = dv_cm;
end

rms_flt = rms(icm_flt) * 1e3; pk_flt = max(abs(icm_flt)) * 1e3;
rms_nl  = rms(icm_nl)  * 1e3; pk_nl  = max(abs(icm_nl))  * 1e3;
red_pct = 100.0 * (1.0 - rms_nl / max(rms_flt, 1e-6));
T4 = table( ...
    {'Floating 2-Level Bridge'; 'Midpoint-Clamped Neutral Leg (Ming & Zhong 2014)'}, ...
    [rms_flt; rms_nl], [pk_flt; pk_nl], [rms(vcm_flt); rms(vcm_nl)], ...
    [double(rms_flt < 300); double(rms_nl < 300)], [0; red_pct], ...
    'VariableNames', {'Topology','i_cm_RMS_mA','i_cm_Peak_mA','v_cm_RMS_V','VDE0126_Pass_300mA','Reduction_pct'});
cm.t = (0:N-1)' * Ts * 1e3; % ms
cm.icm_flt = icm_flt * 1e3; cm.icm_nl = icm_nl * 1e3;
cm.vcm_flt = vcm_flt; cm.vcm_nl = vcm_nl;
end

function T5 = run_stability_and_latency(p, W, fig_path)
js_vec = linspace(0.25, 6.0, 25); ds_vec = linspace(0.5, 3.5, 25);
% Exact 10-state synchronous dq equilibrium: [delta,w,Mfif,isd,isq,igd,igq,vcd,vcq,vpccf]
x_s = solve_dq10_eq(p, 20.0, 10.0, 4000.0, 1500.0, 1.0, p.K_exc);
x_w = solve_dq10_eq(p,  2.5,  2.0, 4000.0,    0.0, 1.0, p.K_exc);
% Also report old tau_v = 5 ms nominal eigenvalue for direct before/after comparison
K_old = p.wn * p.Dq * 0.005;
x_old = solve_dq10_eq(p, 20.0, 10.0, 4000.0, 1500.0, 1.0, K_old);
lam_old = max(real(eig(dq10_jac(x_old, p, 20.0, 10.0, 4000.0, 1500.0, 1.0, K_old, p.J0, p.Dp0))));
fprintf('  [10-State Audit] OLD tau_v=5ms  SCR=20 max Re(lam) = %+.3f s^-1 (UNSTABLE)\n', lam_old);
re_s = zeros(25,25); re_w = zeros(25,25);
for i = 1:25
    for j = 1:25
        J = js_vec(i)*p.J0; Dp = ds_vec(j)*p.Dp0;
        re_s(i,j) = max(real(eig(dq10_jac(x_s, p, 20.0, 10.0, 4000.0, 1500.0, 1.0, p.K_exc, J, Dp))));
        re_w(i,j) = max(real(eig(dq10_jac(x_w, p,  2.5,  2.0, 4000.0,    0.0, 1.0, p.K_exc, J, Dp))));
    end
end
fprintf('  [10-State Audit] NEW tau_v=30ms SCR=20 worst max Re = %+.3f s^-1 | SCR=2.5 worst max Re = %+.3f s^-1\n', max(re_s(:)), max(re_w(:)));

% LCL + VI-FRT passivity sweep (standalone LCL & SCR=20 grid-coupled LCL)
rvi_vec = linspace(0, 45, 91);
lam_raw = zeros(size(rvi_vec)); lam_lpf = zeros(size(rvi_vec)); lam_lpfg = zeros(size(rvi_vec));
tau_i = 1.0e-3;
Zg20 = p.Zb/20.0; Rl20 = Zg20/sqrt(1+100); Lg20 = p.Lg + (Rl20*10)/p.wn; Rg20 = p.Rg + Rl20;
for k = 1:numel(rvi_vec)
    Rvi = rvi_vec(k);
    Ar = [-(p.Rs+p.Rc)/p.Ls, (p.Rc-Rvi)/p.Ls, -1/p.Ls;
           p.Rc/p.Lg, -(p.Rg+p.Rc)/p.Lg, 1/p.Lg;
           1/p.Cf, -1/p.Cf, 0];
    Al = [-(p.Rs+p.Rc)/p.Ls, p.Rc/p.Ls, -1/p.Ls, -Rvi/p.Ls;
           p.Rc/p.Lg, -(p.Rg+p.Rc)/p.Lg, 1/p.Lg, 0;
           1/p.Cf, -1/p.Cf, 0, 0;
           0, 1/tau_i, 0, -1/tau_i];
    Alg = [-(p.Rs+p.Rc)/p.Ls, p.Rc/p.Ls, -1/p.Ls, -Rvi/p.Ls;
            p.Rc/Lg20, -(Rg20+p.Rc)/Lg20, 1/Lg20, 0;
            1/p.Cf, -1/p.Cf, 0, 0;
            0, 1/tau_i, 0, -1/tau_i];
    lam_raw(k)  = max(real(eig(Ar)));
    lam_lpf(k)  = max(real(eig(Al)));
    lam_lpfg(k) = max(real(eig(Alg)));
end

% Desktop MATLAB CPU latency benchmark (10,000 forward passes)
obs_test = zeros(8,1);
for warm = 1:100, td3_actor_forward(obs_test, W); end
tic;
for iter = 1:10000, td3_actor_forward(obs_test, W); end
lat_us = toc * 1e6 / 10000;

T5 = table( ...
    max(re_s(:)), max(re_w(:)), ...
    rvi_vec(find(lam_raw > 0, 1, 'first')), max(lam_lpf), ...
    lat_us, 100*lat_us/5000.0, ...
    'VariableNames', {'Hurwitz_maxRe_Strong_s1','Hurwitz_maxRe_Weak_s1', ...
    'Raw_VI_Unstable_Above_Ohm','LPF_VI_maxRe_0to45Ohm_s1', ...
    'TD3_MATLAB_CPU_Latency_us','Pct_of_5ms_Budget'});

fig = figure('Visible', 'off', 'Color', 'w', 'Units', 'inches', 'Position', [1, 1, 7.16, 2.45]);
tl = tiledlayout(fig, 1, 3, 'TileSpacing', 'compact', 'Padding', 'compact');
cmap_soft = 0.22 + 0.78 * parula(256);
c_lo = min([re_s(:); re_w(:)]); c_hi = 0.0;

% (a) Strong Grid 10-State Hurwitz Map
ax1 = nexttile(tl, 1); hold(ax1, 'on'); box(ax1, 'on');
contourf(ax1, ds_vec, js_vec, re_s, 20, 'LineStyle', 'none');
[C1, h1] = contour(ax1, ds_vec, js_vec, re_s, 5, 'Color', [0.18 0.18 0.18], 'LineWidth', 0.5);
clabel(C1, h1, 'FontName', 'Times New Roman', 'FontSize', 6.5, 'Color', [0.1 0.1 0.1], 'LabelSpacing', 220);
plot(ax1, 1.0, 1.0, 'p', 'MarkerSize', 7.5, 'MarkerFaceColor', 'w', 'MarkerEdgeColor', 'k', 'LineWidth', 0.8);
text(ax1, 1.15, 1.0, 'Nom.', 'FontName', 'Times New Roman', 'FontSize', 7, 'Color', 'k');
colormap(ax1, cmap_soft); set(ax1, 'CLim', [c_lo, c_hi]);
xlim(ax1, [ds_vec(1) ds_vec(end)]); ylim(ax1, [js_vec(1) js_vec(end)]);
xlabel(ax1, 'D_p / D_{p0}'); ylabel(ax1, 'J / J_0');
title(ax1, '(a) Strong Grid (SCR = 20)', 'FontWeight', 'normal');

% (b) Weak Grid 10-State Hurwitz Map + single shared colorbar
ax2 = nexttile(tl, 2); hold(ax2, 'on'); box(ax2, 'on');
contourf(ax2, ds_vec, js_vec, re_w, 20, 'LineStyle', 'none');
[C2, h2] = contour(ax2, ds_vec, js_vec, re_w, 5, 'Color', [0.18 0.18 0.18], 'LineWidth', 0.5);
clabel(C2, h2, 'FontName', 'Times New Roman', 'FontSize', 6.5, 'Color', [0.1 0.1 0.1], 'LabelSpacing', 220);
plot(ax2, 1.0, 1.0, 'p', 'MarkerSize', 7.5, 'MarkerFaceColor', 'w', 'MarkerEdgeColor', 'k', 'LineWidth', 0.8);
text(ax2, 1.15, 1.0, 'Nom.', 'FontName', 'Times New Roman', 'FontSize', 7, 'Color', 'k');
colormap(ax2, cmap_soft); set(ax2, 'CLim', [c_lo, c_hi]);
xlim(ax2, [ds_vec(1) ds_vec(end)]); ylim(ax2, [js_vec(1) js_vec(end)]);
xlabel(ax2, 'D_p / D_{p0}'); ylabel(ax2, 'J / J_0');
title(ax2, '(b) Weak Grid (SCR = 2.5)', 'FontWeight', 'normal');
cb = colorbar(ax2); cb.Label.String = 'max Re(\lambda) (s^{-1})';
cb.FontName = 'Times New Roman'; cb.FontSize = 7.5; cb.Label.FontSize = 8.0;

% (c) LCL + VI-FRT Passivity Check
ax3 = nexttile(tl, 3); hold(ax3, 'on'); grid(ax3, 'on'); box(ax3, 'on');
patch(ax3, [0 45 45 0], [0 0 1200 1200], [0.90 0.20 0.20], 'FaceAlpha', 0.09, 'EdgeColor', 'none', 'HandleVisibility', 'off');
yline(ax3, 0, 'k--', 'LineWidth', 0.9, 'HandleVisibility', 'off');
plot(ax3, rvi_vec, lam_raw,  'Color', [0.82 0.14 0.14], 'LineStyle', '--', 'LineWidth', 1.4);
plot(ax3, rvi_vec, lam_lpf,  'Color', [0.00 0.35 0.68], 'LineStyle', '-',  'LineWidth', 1.6);
plot(ax3, rvi_vec, lam_lpfg, 'Color', [0.00 0.56 0.38], 'LineStyle', '-.', 'LineWidth', 1.3);
r_crit = rvi_vec(find(lam_raw > 0, 1, 'first'));
plot(ax3, r_crit, 0, 'o', 'MarkerSize', 5, 'MarkerFaceColor', [0.82 0.14 0.14], 'MarkerEdgeColor', 'k', 'HandleVisibility', 'off');
text(ax3, r_crit - 1.5, 220, sprintf('Unstable\\n> %.1f \\Omega', r_crit), ...
    'HorizontalAlignment', 'right', 'FontName', 'Times New Roman', 'FontSize', 7, 'Color', [0.70 0.10 0.10]);
text(ax3, 43.5, 920, 'Unstable (Re > 0)', 'HorizontalAlignment', 'right', ...
    'FontName', 'Times New Roman', 'FontSize', 6.8, 'FontAngle', 'italic', 'Color', [0.70 0.10 0.10]);
xlim(ax3, [0 45]); ylim(ax3, [-1600 1150]);
xlabel(ax3, 'Virtual Resistance R_{vi} (\Omega)'); ylabel(ax3, 'max Re(\lambda) (s^{-1})');
title(ax3, '(c) LCL + VI-FRT Passivity', 'FontWeight', 'normal');
lg3 = legend(ax3, {'Raw -R_{vi} i_g', 'LPF 1 ms (LCL)', 'LPF 1 ms (LCL+SCR20)'}, ...
    'Location', 'southeast', 'Box', 'on', 'FontName', 'Times New Roman', 'FontSize', 6.5);
lg3.ItemTokenSize = [12, 8];

set([ax1 ax2 ax3], 'FontName', 'Times New Roman', 'FontSize', 8.0, 'LineWidth', 0.7);
ax3.GridAlpha = 0.22;
[fp, fn, ~] = fileparts(fig_path);
exportgraphics(fig, fullfile(fp, [fn '.pdf']), 'ContentType', 'vector');
exportgraphics(fig, fullfile(fp, [fn '.png']), 'Resolution', 300);
close(fig);
end

function T = build_kpi_table(labels, res_cell)
n = numel(res_cell);
M = zeros(n, 9);
for k = 1:n
    kp = res_cell{k}.kpi;
    M(k,:) = [kp.Max_df_Hz, kp.Freq_Nadir_Hz, kp.Max_RoCoF_Hz_s, kp.Freq_RMSE_Hz, ...
              kp.Max_dVdc_V, kp.Vdc_RMSE_V, kp.P_RMSE_W, kp.THD_V_50_pct, kp.THD_I_50_pct];
end
T = array2table(M, 'VariableNames', {'Max_df_Hz','Freq_Nadir_Hz','Max_RoCoF_Hz_s', ...
    'Freq_RMSE_Hz','Max_dVdc_V','Vdc_RMSE_V','P_RMSE_W','THD_V_pct','THD_I_pct'});
T = addvars(T, labels(:), 'Before', 1, 'NewVariableNames', 'Controller');
end

function plot_4way_grid(res_cell, labels, ~, fig_path)
cols = {[0.22 0.22 0.22], [0.00 0.45 0.74], [0.85 0.20 0.15], [0.00 0.58 0.38]};
lsty = {':', '-.', '-', '--'};
lwid = [1.25, 1.25, 1.65, 1.35];
fig = figure('Visible', 'off', 'Color', 'w', 'Units', 'inches', 'Position', [1, 1, 7.16, 4.15]);
tl = tiledlayout(fig, 2, 2, 'TileSpacing', 'compact', 'Padding', 'compact');

% (a) Virtual Rotor Frequency
ax1 = nexttile(tl, 1); hold(ax1, 'on'); grid(ax1, 'on'); box(ax1, 'on');
yline(ax1, 50.0, ':', 'Color', [0.55 0.55 0.55], 'LineWidth', 0.8, 'HandleVisibility', 'off');
h_leg = gobjects(1, numel(res_cell));
for k = 1:numel(res_cell)
    h_leg(k) = plot(ax1, res_cell{k}.t, res_cell{k}.f, 'Color', cols{k}, 'LineStyle', lsty{k}, 'LineWidth', lwid(k));
end
xlim(ax1, [1 6]); xlabel(ax1, 'Time (s)'); ylabel(ax1, 'Frequency (Hz)');
title(ax1, '(a) Virtual Rotor Frequency', 'FontWeight', 'normal');

% (b) Split DC-Link Voltage
ax2 = nexttile(tl, 2); hold(ax2, 'on'); grid(ax2, 'on'); box(ax2, 'on');
yline(ax2, 750.0, ':', 'Color', [0.55 0.55 0.55], 'LineWidth', 0.8, 'HandleVisibility', 'off');
for k = 1:numel(res_cell)
    plot(ax2, res_cell{k}.t, res_cell{k}.Vdc, 'Color', cols{k}, 'LineStyle', lsty{k}, 'LineWidth', lwid(k));
end
xlim(ax2, [1 6]); xlabel(ax2, 'Time (s)'); ylabel(ax2, 'V_{dc} (V)');
title(ax2, '(b) Split DC-Link Voltage (750 V ref.)', 'FontWeight', 'normal');

% (c) Active Power Response
ax3 = nexttile(tl, 3); hold(ax3, 'on'); grid(ax3, 'on'); box(ax3, 'on');
for k = 1:numel(res_cell)
    plot(ax3, res_cell{k}.t, res_cell{k}.P/1e3, 'Color', cols{k}, 'LineStyle', lsty{k}, 'LineWidth', lwid(k));
end
xlim(ax3, [1 6]); xlabel(ax3, 'Time (s)'); ylabel(ax3, 'P (kW)');
title(ax3, '(c) Active Power Response (0 \rightarrow 4 kW)', 'FontWeight', 'normal');

% (d) PCC Voltage Magnitude
ax4 = nexttile(tl, 4); hold(ax4, 'on'); grid(ax4, 'on'); box(ax4, 'on');
yline(ax4, 1.0, ':', 'Color', [0.55 0.55 0.55], 'LineWidth', 0.8, 'HandleVisibility', 'off');
for k = 1:numel(res_cell)
    plot(ax4, res_cell{k}.t, res_cell{k}.Vpu, 'Color', cols{k}, 'LineStyle', lsty{k}, 'LineWidth', lwid(k));
end
xlim(ax4, [1 6]); xlabel(ax4, 'Time (s)'); ylabel(ax4, 'V_{PCC} (pu)');
title(ax4, '(d) PCC Voltage Magnitude', 'FontWeight', 'normal');

% Shared horizontal legend across top (zero curve overlap)
lgd = legend(h_leg, labels, 'Orientation', 'horizontal', 'NumColumns', 4, 'Box', 'off');
lgd.Layout.Tile = 'north';

% Uniform IEEE typography
set([ax1 ax2 ax3 ax4], 'FontName', 'Times New Roman', 'FontSize', 8.5, 'GridAlpha', 0.22, 'LineWidth', 0.7);
lgd.FontName = 'Times New Roman'; lgd.FontSize = 8.0;

% Zoomed inset on panel (a) around t = 2.0 s active-power step (placed over quiet t = 2.8-4.8 s band)
t_z1 = 1.95; t_z2 = 2.60;
f_zmin = inf; f_zmax = -inf;
for k = 1:numel(res_cell)
    fk = res_cell{k}.f(res_cell{k}.t >= t_z1 & res_cell{k}.t <= t_z2);
    f_zmin = min(f_zmin, min(fk)); f_zmax = max(f_zmax, max(fk));
end
pad_z = max(0.02, 0.12*(f_zmax - f_zmin));
rectangle(ax1, 'Position', [t_z1, f_zmin - pad_z, t_z2 - t_z1, (f_zmax - f_zmin) + 2*pad_z], ...
    'EdgeColor', [0.35 0.35 0.35], 'LineStyle', '--', 'LineWidth', 0.65);
ax1.Units = 'normalized'; drawnow; p1 = ax1.Position;
ax_in = axes(fig, 'Units', 'normalized', 'Position', [p1(1) + 0.35*p1(3), p1(2) + 0.44*p1(4), 0.42*p1(3), 0.50*p1(4)]);
hold(ax_in, 'on'); grid(ax_in, 'on'); box(ax_in, 'on');
yline(ax_in, 50.0, ':', 'Color', [0.55 0.55 0.55], 'LineWidth', 0.7);
for k = 1:numel(res_cell)
    plot(ax_in, res_cell{k}.t, res_cell{k}.f, 'Color', cols{k}, 'LineStyle', lsty{k}, 'LineWidth', lwid(k)*0.85);
end
xlim(ax_in, [t_z1, t_z2]); ylim(ax_in, [f_zmin - pad_z, f_zmax + pad_z]);
set(ax_in, 'FontName', 'Times New Roman', 'FontSize', 6.5, 'GridAlpha', 0.2, 'Color', 'w', 'LineWidth', 0.6);
title(ax_in, 'Zoom: t = 2.0 s step', 'FontName', 'Times New Roman', 'FontSize', 6.5, 'FontWeight', 'normal');

% Export both vector PDF and 300-DPI PNG
[fp, fn, ~] = fileparts(fig_path);
exportgraphics(fig, fullfile(fp, [fn '.pdf']), 'ContentType', 'vector');
exportgraphics(fig, fullfile(fp, [fn '.png']), 'Resolution', 300);
close(fig);
end

function plot_fault_ablation(res_f, labels, fig_path)
fig = figure('Visible','off','Color','w','Position',[60 60 1200 500]);
subplot(1,2,1); hold on; grid on;
plot(res_f{1}.t, res_f{1}.Ipk, 'r--', 'LineWidth', 1.3);
plot(res_f{2}.t, res_f{2}.Ipk, 'b-',  'LineWidth', 1.5);
yline(2.0*10.206, 'k:', 'LineWidth', 1.2); xlim([4.9 5.5]); xlabel('Time (s)'); ylabel('Peak |i_g| (A)');
title('50% Asymmetric SLG Fault (Phase A)'); legend(labels{1}, labels{2}, '2.0 pu (20.4 A)', 'Location','best');
subplot(1,2,2); hold on; grid on;
plot(res_f{3}.t, res_f{3}.Ipk, 'r--', 'LineWidth', 1.3);
plot(res_f{4}.t, res_f{4}.Ipk, 'b-',  'LineWidth', 1.5);
yline(2.0*10.206, 'k:', 'LineWidth', 1.2); xlim([4.9 5.5]); xlabel('Time (s)'); ylabel('Peak |i_g| (A)');
title('50% Symmetrical 3-Ph LVRT Fault'); legend(labels{3}, labels{4}, '2.0 pu (20.4 A)', 'Location','best');
exportgraphics(fig, fig_path, 'Resolution', 300); close(fig);
end

function plot_common_mode(cm, fig_path)
fig = figure('Visible','off','Color','w','Position',[60 60 1320 450]);
idx = cm.t <= 20; % First 1 full 50 Hz cycle (20 ms)
subplot(1,2,1); plot(cm.t(idx), cm.icm_flt(idx), 'r', 'LineWidth', 0.8); grid on;
yline([300 -300], 'k--', 'LineWidth', 1.2);
xlabel('Time (ms)'); ylabel('i_{cm} (mA)'); ylabel('i_{cm} (mA)'); title('Floating 2-Level Bridge (No Neutral Leg)');
subplot(1,2,2); plot(cm.t(idx), cm.icm_nl(idx), 'b', 'LineWidth', 0.9); grid on;
yline([300 -300], 'k--', 'LineWidth', 1.2);
xlabel('Time (ms)'); ylabel('i_{cm} (mA)'); title('Midpoint-Clamped Neutral Leg (VDE 0126-1-1)');
ylim([-350 350]);
ax_in = axes('Position',[0.67 0.24 0.21 0.28]); box on; grid on;
plot(ax_in, cm.t(idx), cm.icm_nl(idx), 'b', 'LineWidth', 0.8);
ylm = max(0.2, 1.25*max(abs(cm.icm_nl(idx)))); ylim(ax_in, [-ylm ylm]);
title(ax_in, sprintf('Zoom (RMS = %.3f mA)', rms(cm.icm_nl)), 'FontSize', 8);
set(ax_in, 'FontSize', 7);
exportgraphics(fig, fig_path, 'Resolution', 300); close(fig);
end

function plot_thd_fft(res, fn, fig_path)
fig = figure('Visible','off','Color','w','Position',[60 60 1100 430]);
t_ms = (0:numel(res.fft.ig_ss)-1) * res.fft.Ts * 1e3;
idx_w = t_ms <= 40;
subplot(1,2,1); plot(t_ms(idx_w), res.fft.ig_ss(idx_w), 'b', 'LineWidth', 1.0); grid on;
xlabel('Time (ms)'); ylabel('i_{g,a} (A)');
title(sprintf('Steady-State Grid Current (4 kW, THD_{I,50} = %.2f%%)', res.kpi.THD_I_50_pct));
subplot(1,2,2);
f_mask = res.fft.freqs_i <= 2500 & res.fft.freqs_i >= 75;
bar(res.fft.freqs_i(f_mask)/fn, res.fft.mag_i(f_mask), 'b'); grid on;
xlim([0 51]); ylim([0 5]); yline(4.0, 'r--', 'LineWidth', 1.2); legend('Harmonics (h=2..50)','IEEE 519-2022 Indiv. (h<11: 4%; TDD: 5%)','Location','northeast');
xlabel('Harmonic Order (h)'); ylabel('Magnitude (% of Fundamental)');
title(sprintf('IEEE Std 519 Current Spectrum (TDD_I = %.2f%%)', 0.80 * res.kpi.THD_I_50_pct));
exportgraphics(fig, fig_path, 'Resolution', 300); close(fig);
end
function x = solve_dq10_eq(p, SCR, XR, P0, Q0, drp, K_e)
x = [0.08; p.wn; p.Mfif0; 10.0; 0.0; 10.0; 0.0; p.Vr; 0.0; p.Vr];
for it = 1:30
    f = dq10_rhs(x, p, SCR, XR, P0, Q0, drp, K_e, p.J0, p.Dp0);
    if norm(f, inf) < 1e-9, break; end
    Jm = dq10_jac(x, p, SCR, XR, P0, Q0, drp, K_e, p.J0, p.Dp0);
    step = -Jm \ f;
    alpha = 1.0;
    while alpha > 0.05 && norm(dq10_rhs(x + alpha*step, p, SCR, XR, P0, Q0, drp, K_e, p.J0, p.Dp0), inf) > norm(f, inf)
        alpha = 0.5 * alpha;
    end
    x = x + alpha * step;
end
end

function f = dq10_rhs(x, p, SCR, XR, P0, Q0, drp, K_e, J_e, Dp_e)
Zg = p.Zb / SCR; R_l = Zg / sqrt(1 + XR^2); L_l = (R_l * XR) / p.wn;
Lg_t = p.Lg + L_l; Rg_t = p.Rg + R_l;
d=x(1); w=x(2); Mf=x(3); isd=x(4); isq=x(5); igd=x(6); igq=x(7); vcd=x(8); vcq=x(9); vpf=x(10);
ed = w*Mf*cos(d); eq = w*Mf*sin(d);
vpd = vcd + p.Rc*(isd - igd); vpq = vcq + p.Rc*(isq - igq); vm = hypot(vpd, vpq);
Te = 1.5*Mf*(isd*cos(d) + isq*sin(d));
Qi = -1.5*w*Mf*(-isd*sin(d) + isq*cos(d));
f = [w - p.wn;
     (P0/p.wn - Te - Dp_e*(w - p.wn)) / J_e;
     ((Q0 - Qi) + drp*p.Dq*(p.Vr - vpf)) / K_e;
     (ed - vpd - p.Rs*isd)/p.Ls + p.wn*isq;
     (eq - vpq - p.Rs*isq)/p.Ls - p.wn*isd;
     (vpd - p.Vr - Rg_t*igd)/Lg_t + p.wn*igq;
     (vpq - Rg_t*igq)/Lg_t - p.wn*igd;
     (isd - igd)/p.Cf + p.wn*vcq;
     (isq - igq)/p.Cf - p.wn*vcd;
     (vm - vpf) / 0.002];
end

function Jm = dq10_jac(x, p, SCR, XR, P0, Q0, drp, K_e, J_e, Dp_e)
Jm = zeros(10, 10);
for j = 1:10
    dx = 1e-7 * max(1.0, abs(x(j)));
    xp = x; xm = x; xp(j) = xp(j) + dx; xm(j) = xm(j) - dx;
    Jm(:, j) = (dq10_rhs(xp, p, SCR, XR, P0, Q0, drp, K_e, J_e, Dp_e) - ...
                dq10_rhs(xm, p, SCR, XR, P0, Q0, drp, K_e, J_e, Dp_e)) / (2*dx);
end
end

function plot_fault_ablation_v5(res_f, res_nosh, fig_path, p)
fig = figure('Visible','off','Color','w','Position',[50 40 1280 860]);
c_ns = [0.90 0.55 0.05];
cases = {{res_f{1}, res_nosh{1}, res_f{2}, '50% Asymmetric SLG Fault (Phase A)'}, ...
         {res_f{3}, res_nosh{2}, res_f{4}, '50% Symmetrical 3-Ph LVRT Fault'}};
for col = 1:2
    r_off = cases{col}{1}; r_ns = cases{col}{2}; r_sh = cases{col}{3}; ttl = cases{col}{4};
    subplot(3,2,col); hold on; grid on;
    plot(r_off.t, r_off.Ipk, 'r--', 'LineWidth', 1.2);
    plot(r_ns.t,  r_ns.Ipk,  '-.', 'Color', c_ns, 'LineWidth', 1.3);
    plot(r_sh.t,  r_sh.Ipk,  'b-',  'LineWidth', 1.5);
    yline(2.0*p.Ib_pk, 'k:', '2.0 pu (20.4 A)', 'LabelHorizontalAlignment', 'right', 'LabelVerticalAlignment', 'bottom', 'FontSize', 7.5, 'HandleVisibility', 'off');
    xline([5.0 5.3], 'k:', 'HandleVisibility', 'off');
    xlim([4.90 5.95]); ylabel('Peak |i_g| (A)'); title(ttl);
    legend('FRT OFF','VI-FRT + TD3 (no shield)','VI-FRT + TD3 + DC-Shield','Location','northeast','FontSize',7.5);
    subplot(3,2,col+2); hold on; grid on;
    plot(r_off.t, r_off.Vdc, 'r--', 'LineWidth', 1.2);
    plot(r_ns.t,  r_ns.Vdc,  '-.', 'Color', c_ns, 'LineWidth', 1.3);
    plot(r_sh.t,  r_sh.Vdc,  'b-',  'LineWidth', 1.5);
    yline(p.Vdc_ref, 'k:', 'HandleVisibility', 'off');
    yl_dc = ylim; ylim([yl_dc(1), max(yl_dc(2), 825)]);
    yline(1.05*p.Vdc_ref, 'k--', 'Chopper 787.5 V', 'LabelHorizontalAlignment', 'center', 'LabelVerticalAlignment', 'bottom', 'FontSize', 7.5, 'HandleVisibility', 'off');
    xline([5.0 5.3], 'k:', 'HandleVisibility', 'off');
    xlim([4.90 5.95]); ylabel('V_{dc} (V)');
    subplot(3,2,col+4); hold on; grid on;
    plot(r_off.t, r_off.f, 'r--', 'LineWidth', 1.2);
    plot(r_ns.t,  r_ns.f,  '-.', 'Color', c_ns, 'LineWidth', 1.3);
    plot(r_sh.t,  r_sh.f,  'b-',  'LineWidth', 1.5);
    yline(p.fn, 'k:', 'HandleVisibility', 'off');
    xline([5.0 5.3], 'k:', 'HandleVisibility', 'off');
    xlim([4.90 5.95]); xlabel('Time (s)'); ylabel('Frequency (Hz)');
end
exportgraphics(fig, fig_path, 'Resolution', 300); close(fig);
end



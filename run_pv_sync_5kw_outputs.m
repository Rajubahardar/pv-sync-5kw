function run_pv_sync_5kw_outputs()
% RUN_PV_SYNC_5KW_OUTPUTS  Single canonical runner for PV_Sync_5kW_Unified.slx
% Generates ALL audited tables, figures (300-DPI PNG + vector PDF), and
% audit_summary.txt inside ./pv_sync_5kw_outputs/ using relative paths only.

clc; close all;
proj_dir = fileparts(mfilename('fullpath'));
if isempty(proj_dir), proj_dir = pwd; end
out_dir  = fullfile(proj_dir, 'pv_sync_5kw_outputs');
if ~isfolder(out_dir), mkdir(out_dir); end

mdl_name = 'PV_Sync_5kW_Unified';
mdl_path = fullfile(proj_dir, [mdl_name '.slx']);
if ~isfile(mdl_path)
    build_pv_sync_5kw(mdl_name);
end
load_system(mdl_name);
evalin('base', get_param(mdl_name, 'PreLoadFcn'));

% Shared physical constants
p.Pn = 5000.0; p.Vn_LL = 400.0; p.fn = 50.0; p.wn = 2*pi*p.fn;
p.Vr = sqrt(2)*p.Vn_LL/sqrt(3); p.Vdc_ref = 750.0; p.fsw = 15000.0;
p.Zb = p.Vn_LL^2/p.Pn; p.Ib_pk = sqrt(2)*p.Pn/(sqrt(3)*p.Vn_LL);
p.Ls = 3.6e-3; p.Rs = 0.09; p.Lg = 1.8e-3; p.Rg = 0.06;
p.Cf = 4.7e-6; p.Rc = 5.3; p.tau_i = 1e-3; p.tau_vpf = 2e-3;
p.Dp0 = p.Pn/(p.wn^2*0.005); p.J0 = p.Dp0*0.020;
p.Dq = p.Pn/(0.05*p.Vr); p.K_exc = p.wn*p.Dq*0.030; p.Mfif0 = p.Vr/p.wn;

Ts_avg = 10e-6;                    % Averaged-PWM time-domain step (fast)
Ts_hw     = 1.0/(40.0*p.fsw);     % 1.6667 us for Test 5 CM/LVRT
Ts_hw_fft = 1.0/(400.0*p.fsw);    % 166.67 ns (Nsw=400) for Test 4 FFT

log_fid = fopen(fullfile(out_dir, 'audit_summary.txt'), 'w');
cleanup = onCleanup(@() fclose(log_fid));
tee = @(fmt, varargin) tee_print(log_fid, fmt, varargin{:});

tee('=== PV_Sync_5kW_Unified Canonical Audit & Output Suite ===\n');
tee('Date: %s | Model: %s\n\n', char(datetime('now')), mdl_path);

%% 1. TEST 1: STRONG GRID (SCR=20, X/R=10) — AVERAGED-PWM 4-WAY
tee('=== TEST 1: STRONG GRID (SCR=20, X/R=10, averaged-PWM, Ts=10 us) ===\n');
modes  = [0, 1, 2, 3];
labels = {'Fixed Nominal', 'Analytical Adaptive', '5 kW-Native TD3', '5 kW-Native TD3 + DC-Shield'};
res_s  = cell(1,4);
for m = 1:4
    cfg = make_cfg(Ts_avg, modes(m), 0, 0.05, 20.0, 10.0, 0, 0, 0, 1500.0, 0, 0, 0.05, 0, 500e-9, 5.0);
    res_s{m} = run_slx_case(mdl_name, cfg, 6.0, max(1, round(1e-3/Ts_avg)), p);
    tee('  [%s] df=%.4f Hz | RoCoF=%.2f Hz/s | dVdc=%.2f V | PRMSE=%.1f W\n', ...
        labels{m}, res_s{m}.Max_df_Hz, res_s{m}.Max_RoCoF, res_s{m}.Max_dVdc_V, res_s{m}.P_RMSE_W);
end
T1 = pack_kpi_table(labels, res_s);
writetable(T1, fullfile(out_dir, 'table1_strong_grid.csv'));
plot_4way(res_s, labels, 'Strong Grid (SCR=20, X/R=10) — Averaged-PWM EMT', ...
    fullfile(out_dir, 'fig1_strong_grid_4way'));

%% 2. TEST 2: WEAK GRID (SCR=2.5, X/R=2.0) — AVERAGED-PWM 4-WAY
tee('\n=== TEST 2: WEAK GRID (SCR=2.5, X/R=2.0, averaged-PWM, Ts=10 us) ===\n');
res_w = cell(1,4);
for m = 1:4
    cfg = make_cfg(Ts_avg, modes(m), 0, 0.05, 2.5, 2.0, 0, 0, 0, 0.0, 1, 0, 0.05, 0, 500e-9, 5.0);
    res_w{m} = run_slx_case(mdl_name, cfg, 6.0, max(1, round(1e-3/Ts_avg)), p);
    tee('  [%s] df=%.4f Hz | RoCoF=%.2f Hz/s | dVdc=%.2f V | PRMSE=%.1f W\n', ...
        labels{m}, res_w{m}.Max_df_Hz, res_w{m}.Max_RoCoF, res_w{m}.Max_dVdc_V, res_w{m}.P_RMSE_W);
end
T2 = pack_kpi_table(labels, res_w);
writetable(T2, fullfile(out_dir, 'table2_weak_grid.csv'));
plot_4way(res_w, labels, 'Weak Grid (SCR=2.5, X/R=2.0) — Averaged-PWM EMT', ...
    fullfile(out_dir, 'fig2_weak_grid_4way'));

%% 3. TEST 3: COMPONENT-ISOLATED 4-WAY FRT ABLATION (I_s,pk AND I_g,pk)
tee('\n=== TEST 3: ISOLATED FRT ABLATION (20 ms hold, <8% clear, 60 ms lockout) ===\n');
frt_spec = {
    '50% SLG | OFF',                  1, 0.50, 0, 0;
    '50% SLG | Tier-2 i_s Clamp',     1, 0.50, 0, 1;
    '50% SLG | Tier-1 LPF-VI Only',   1, 0.50, 1, 0;
    '50% SLG | Full Two-Tier',        1, 0.50, 1, 1;
    '50% LVRT | OFF',                 2, 0.50, 0, 0;
    '50% LVRT | Tier-2 i_s Clamp',    2, 0.50, 0, 1;
    '50% LVRT | Tier-1 LPF-VI Only',  2, 0.50, 1, 0;
    '50% LVRT | Full Two-Tier',       2, 0.50, 1, 1;
    '30% SLG | Full Two-Tier',        1, 0.30, 1, 1;
    '70% SLG | Full Two-Tier',        1, 0.70, 1, 1;
    '30% LVRT | Full Two-Tier',       2, 0.30, 1, 1;
    '70% LVRT | Full Two-Tier',       2, 0.70, 1, 1;
    };
nF = size(frt_spec, 1);
res_f = cell(nF, 1);
f_lbl = frt_spec(:,1);
Is_pk = zeros(nF,1); Ig_pk = zeros(nF,1); df_f = zeros(nF,1);
fmin_f = zeros(nF,1); dvdc_f = zeros(nF,1); rec_f = zeros(nF,1);
for i = 1:nF
    cfg = make_cfg(Ts_avg, 3, frt_spec{i,2}, frt_spec{i,3}, 20.0, 10.0, ...
                   frt_spec{i,4}, frt_spec{i,5}, 0, 1500.0, 1, 0, 0.05, 0, 500e-9, 5.0);
    r = run_slx_case(mdl_name, cfg, 6.0, max(1, round(1e-3/Ts_avg)), p);
    res_f{i} = r;
    Is_pk(i) = r.I_s_pk_A; Ig_pk(i) = r.I_g_pk_A;
    df_f(i) = r.Max_df_Hz; fmin_f(i) = r.Freq_Nadir_Hz;
    dvdc_f(i) = r.Max_dVdc_V; rec_f(i) = r.Recovered;
    tee('  %-30s | Is_pk=%5.2f A (%4.2f pu) | Ig_pk=%5.2f A (%4.2f pu) | df=%.4f Hz | dVdc=%6.2f V | Rec=%d\n', ...
        f_lbl{i}, Is_pk(i), Is_pk(i)/p.Ib_pk, Ig_pk(i), Ig_pk(i)/p.Ib_pk, df_f(i), dvdc_f(i), rec_f(i));
end
T3 = table(f_lbl, Is_pk, Is_pk/p.Ib_pk, Ig_pk, Ig_pk/p.Ib_pk, fmin_f, df_f, dvdc_f, rec_f, ...
    'VariableNames', {'Scenario','Is_pk_A','Is_pk_pu','Ig_pk_A','Ig_pk_pu','fmin_Hz','df_max_Hz','dVdc_max_V','Recovered'});
writetable(T3, fullfile(out_dir, 'table3_frt_isolated_ablation.csv'));
plot_frt_ablation(res_f(1:8), f_lbl(1:8), p.Ib_pk, fullfile(out_dir, 'fig3_frt_ablation'));

%% 4. TEST 4: HARD-SWITCHED 15 kHz PWM STEADY-STATE FFT + CM SENSITIVITY
tee('\n=== TEST 4: HARD-SWITCHED 15 kHz PWM FFT (t in [2.60, 2.80] s) ===\n');
cfg_hw = make_cfg(Ts_hw_fft, 3, 0, 0.05, 20.0, 10.0, 1, 1, 1, 1500.0, 0, 0, 0.05, 0, 500e-9, 5.0);
r_hw = run_slx_case(mdl_name, cfg_hw, 2.82, 10, p); % Keep 600 kHz log rate (1.69M pts, ~0.38 GB)
fft_res = compute_ieee519_fft(r_hw, p, [2.60 2.80]);
tee('  Hard-PWM: THD_I50=%.3f%% | TDD_I=%.3f%% | THD_V50=%.3f%% | Worst h(35..50): h=%d (%.3f%% of I_L)\n', ...
    fft_res.THD_I50, fft_res.TDD_I, fft_res.THD_V50, fft_res.h_worst, fft_res.h_worst_pct_IL);
writetable(fft_res.T_bins, fullfile(out_dir, 'table5_hardpwm_fft_ieee519.csv'));
plot_fft(fft_res, fullfile(out_dir, 'fig5_hardpwm_fft'));

% Co-simulated Common-Mode Sensitivity (Model-Based Comparative Analysis ONLY)
tee('\n=== TEST 5: CO-SIMULATED CM SENSITIVITY (Model-Based, Not Lab Compliance) ===\n');
cm_spec = {
    'Ideal Matched',       0.00, 0.05, 0.0e-6, 500e-9, 5.0;
    '+/-10% Cap Mismatch', 0.10, 0.05, 0.0e-6, 500e-9, 5.0;
    '15% Unbalance',       0.00, 0.15, 0.0e-6, 500e-9, 5.0;
    '1.5 us Dead-Time',    0.00, 0.05, 1.5e-6, 500e-9, 5.0;
    '2.0 us Dead-Time',    0.00, 0.05, 2.0e-6, 500e-9, 5.0;
    '1 uF C_pvg',          0.00, 0.05, 0.0e-6, 1.0e-6, 5.0;
    'Worst Combined',      0.10, 0.15, 2.0e-6, 1.0e-6, 5.0;
    };
nC = size(cm_spec,1);
cm_lbl = cm_spec(:,1);
icm_flt_rms = zeros(nC,1); icm_nl_rms = zeros(nC,1); icm_nl_pk = zeros(nC,1);
iLn_rms = zeros(nC,1); dvcap_pk = zeros(nC,1);
cm_win_save = [];
for i = 1:nC
    cfg_cm = make_cfg(Ts_hw, 3, 0, 0.05, 20.0, 10.0, 1, 1, 1, 1500.0, 0, ...
                      cm_spec{i,2}, cm_spec{i,3}, cm_spec{i,4}, cm_spec{i,5}, cm_spec{i,6});
    rcm = run_slx_case(mdl_name, cfg_cm, 2.72, 1, p);
    mw = (rcm.t >= 2.60 & rcm.t < 2.70);
    icm_flt_rms(i) = 1e3*sqrt(mean(rcm.icm_flt(mw).^2));
    icm_nl_rms(i)  = 1e3*sqrt(mean(rcm.icm_nl(mw).^2));
    icm_nl_pk(i)   = 1e3*max(abs(rcm.icm_nl(mw)));
    iLn_rms(i)     = sqrt(mean(rcm.i_Ln(mw).^2));
    dvcap_pk(i)    = max(abs(rcm.dVcap(mw)));
    if i == 1, cm_win_save = struct('t', rcm.t(mw)-2.60, 'flt', 1e3*rcm.icm_flt(mw), 'nl', 1e3*rcm.icm_nl(mw)); end
    tee('  %-20s | Floating=%7.2f mA | Neutral-Leg=%7.3f mA (pk %.3f mA) | dVcap=%.3f V\n', ...
        cm_lbl{i}, icm_flt_rms(i), icm_nl_rms(i), icm_nl_pk(i), dvcap_pk(i));
end
T4 = table(cm_lbl, icm_flt_rms, icm_nl_rms, icm_nl_pk, iLn_rms, dvcap_pk, ...
    'VariableNames', {'Corner','Floating_RMS_mA','NeutralLeg_RMS_mA','NeutralLeg_Pk_mA','iLn_RMS_A','dVcap_Pk_V'});
writetable(T4, fullfile(out_dir, 'table4_cm_sensitivity.csv'));
plot_cm(cm_win_save, T4, fullfile(out_dir, 'fig4_cm_comparison'));

% 1 Hard-PWM Transient Spot-Check (50% LVRT)
cfg_hwt = make_cfg(Ts_hw, 3, 2, 0.50, 20.0, 10.0, 1, 1, 1, 1500.0, 1, 0, 0.05, 0, 500e-9, 5.0);
r_hwt = run_slx_case(mdl_name, cfg_hwt, 5.45, max(1, round(0.2e-3/Ts_hw)), p);
tee('  Hard-PWM 50%% LVRT spot-check: Is_pk=%.2f A | Ig_pk=%.2f A | df=%.4f Hz | dVdc=%.2f V\n', ...
    r_hwt.I_s_pk_A, r_hwt.I_g_pk_A, r_hwt.Max_df_Hz, r_hwt.Max_dVdc_V);

%% 5. TEST 6: UNIFIED 2 ms HURWITZ STABILITY & SEPARATE PASSIVITY CHECK
tee('\n=== TEST 6: UNIFIED 2 ms HURWITZ EIGENVALUES & NUMERICAL PASSIVITY (1 Hz-7.5 kHz) ===\n');
[T6, st] = run_hurwitz_and_passivity(p, tee);
writetable(T6, fullfile(out_dir, 'table6_stability_passivity.csv'));
plot_stability_passivity(st, fullfile(out_dir, 'fig6_hurwitz_and_passivity'));

%% 6. TEST 7: TD3 WEIGHT, ACTION SATURATION & DESKTOP MATLAB LATENCY AUDIT
tee('\n=== TEST 7: TD3 SATURATION & DESKTOP MATLAB CPU LATENCY ===\n');
T7 = audit_td3_and_latency(proj_dir, res_s{4}, res_w{4}, res_f{4}, res_f{8}, tee);
writetable(T7, fullfile(out_dir, 'table7_td3_audit.csv'));

tee('\n[DONE] All unified outputs written to: %s\n', out_dir);
end

%% =========================================================================
%  SIMULINK EXECUTION & KPI EXTRACTION
%% =========================================================================
function cfg = make_cfg(Ts, mode_id, fault_id, sag_d, SCR, XR, vi_en, ilim_en, ...
                        hard_pwm, Qstep, droop_always, cap_mis, unb, t_dead, C_pvg, R_gnd)
cfg = [Ts; mode_id; fault_id; sag_d; SCR; XR; vi_en; ilim_en; hard_pwm; Qstep; ...
       droop_always; cap_mis; unb; t_dead; C_pvg; R_gnd; 4000.0; 1.0; 5.0; 5.3; ...
       6.0; 1.25; 0.30; 30.0; 20e-3; 60e-3; 0.08];
end

function r = run_slx_case(mdl_name, cfg, StopT, log_decim, p)
in = Simulink.SimulationInput(mdl_name);
in = in.setVariable('Ts_sim', cfg(1));
in = in.setVariable('StopT', StopT);
in = in.setVariable('log_decim', log_decim);
in = in.setVariable('cfg_vec', cfg);
in = in.setModelParameter('FixedStep', num2str(cfg(1), '%.15g'), 'StopTime', num2str(StopT, '%.15g'));
out = sim(in);

t      = out.get('log_t_s');      t = t(:);
ev     = squeeze_2d(out.get('log_ev'),     10);
s_lcl  = squeeze_2d(out.get('log_s_lcl'),  18);
s_pv   = squeeze_2d(out.get('log_s_pv'),    6);
adp_o  = squeeze_2d(out.get('log_adp_o'),   6);
frt_o  = squeeze_2d(out.get('log_frt_o'), 7);
sync_o = squeeze_2d(out.get('log_sync_o'),  9);
cm_o   = squeeze_2d(out.get('log_cm_o'),    6);

r.t       = t;
r.P_set   = ev(:,5);
r.i_s     = s_lcl(:,1:3);
r.i_g     = s_lcl(:,4:6);
r.v_c     = s_lcl(:,7:9);
r.v_pcc   = r.v_c + p.Rc*(r.i_s - r.i_g);
r.V_dc    = s_pv(:,3);
r.J_sc    = adp_o(:,3);
r.Dp_sc   = adp_o(:,4);
r.a_raw   = adp_o(:,5:6);
r.frt_act = frt_o(:,1);
r.f       = sync_o(:,4);
r.P       = sync_o(:,5);
r.Q       = sync_o(:,6);
r.vm      = sync_o(:,7);
r.icm_flt = cm_o(:,1);
r.icm_nl  = cm_o(:,2);
r.i_Ln    = cm_o(:,5);
r.dVcap   = cm_o(:,6);

mk = (t >= 1.05);
r.Max_df_Hz     = max(abs(r.f(mk) - p.fn));
r.Freq_Nadir_Hz = min(r.f(mk));
r.Freq_RMSE_Hz  = sqrt(mean((r.f(mk) - p.fn).^2));
dt_v = max(diff(t(mk)), 1e-6);
r.Max_RoCoF     = max(abs(diff(r.f(mk))) ./ dt_v);
r.Max_dVdc_V    = max(abs(r.V_dc(mk) - p.Vdc_ref));
r.Vdc_RMSE_V    = sqrt(mean((r.V_dc(mk) - p.Vdc_ref).^2));
r.P_RMSE_W      = sqrt(mean((r.P(mk) - r.P_set(mk)).^2));
r.I_s_pk_A      = max(max(abs(r.i_s(mk,:))));
r.I_g_pk_A      = max(max(abs(r.i_g(mk,:))));
m_rec = (t >= StopT - 0.15 & t <= StopT - 0.05);
if any(m_rec)
    r.Recovered = double(max(abs(r.f(m_rec) - p.fn)) < 0.05 && max(abs(r.V_dc(m_rec) - p.Vdc_ref)) < 5.0);
else
    r.Recovered = NaN;
end
end

function M = squeeze_2d(raw, ncol)
if ndims(raw) == 3
    % [ncol x 1 x N] -> [N x ncol]
    M = reshape(raw, ncol, []).';
elseif size(raw, 2) == ncol
    M = raw;
elseif size(raw, 1) == ncol
    M = raw.';
else
    M = reshape(raw, [], ncol);
end
end

function T = pack_kpi_table(labels, res_cell)
n = numel(res_cell);
df = zeros(n,1); rc = zeros(n,1); fr = zeros(n,1); dv = zeros(n,1);
vr = zeros(n,1); pr = zeros(n,1); is_pk = zeros(n,1); ig_pk = zeros(n,1);
for k = 1:n
    df(k) = res_cell{k}.Max_df_Hz;
    rc(k) = res_cell{k}.Max_RoCoF;
    fr(k) = res_cell{k}.Freq_RMSE_Hz;
    dv(k) = res_cell{k}.Max_dVdc_V;
    vr(k) = res_cell{k}.Vdc_RMSE_V;
    pr(k) = res_cell{k}.P_RMSE_W;
    is_pk(k) = res_cell{k}.I_s_pk_A;
    ig_pk(k) = res_cell{k}.I_g_pk_A;
end
T = table(labels(:), df, rc, fr, dv, vr, pr, is_pk, ig_pk, ...
    'VariableNames', {'Controller','Max_df_Hz','Max_RoCoF_Hz_s','Freq_RMSE_Hz', ...
                      'Max_dVdc_V','Vdc_RMSE_V','P_RMSE_W','Is_pk_A','Ig_pk_A'});
end

%% =========================================================================
%  FFT / IEEE 519-2022 CHECK
%% =========================================================================
function res = compute_ieee519_fft(r, p, twin)
mw = (r.t >= twin(1) & r.t < twin(2));
ig = r.i_g(mw,1); vp = r.v_pcc(mw,1);
N = numel(ig);
fs_eff = 1.0 / mean(diff(r.t(mw)));
Yi = abs(fft(ig))/N; Yi = 2*Yi(1:floor(N/2));
Yv = abs(fft(vp))/N; Yv = 2*Yv(1:floor(N/2));
fv = (0:numel(Yi)-1).' * (fs_eff / N);
h_idx = zeros(50,1);
for h = 1:50
    [~, idx] = min(abs(fv - h*p.fn));
    h_idx(h) = idx;
end
I1 = Yi(h_idx(1)); V1 = Yv(h_idx(1));
Ih = Yi(h_idx(2:50)); Vh = Yv(h_idx(2:50));
res.THD_I50 = 100 * sqrt(sum(Ih.^2)) / I1;
res.THD_V50 = 100 * sqrt(sum(Vh.^2)) / V1;
res.TDD_I   = 100 * sqrt(sum(Ih.^2)) / p.Ib_pk;
pct_I1 = 100 * Ih / I1;
pct_IL = 100 * Ih / p.Ib_pk;
pct_V1 = 100 * Vh / V1;
[hw_val, hw_pos] = max(pct_IL(34:49)); % h=35..50
res.h_worst = 34 + hw_pos;
res.h_worst_pct_IL = hw_val;
h_num = (2:50).';
res.T_bins = table(h_num, pct_I1, pct_IL, pct_V1, ...
    'VariableNames', {'Harmonic_h','I_pct_of_I1','I_pct_of_IL','V_pct_of_V1'});
res.f_hz = fv; res.Yi_pct = 100*Yi/I1; res.Yv_pct = 100*Yv/V1;
end

%% =========================================================================
%  UNIFIED 2 ms HURWITZ STABILITY & SEPARATE PASSIVITY VERIFICATION
%% =========================================================================
function [T6, st] = run_hurwitz_and_passivity(p, tee)
% 1) 10-state dq Hurwitz eigenvalue sweep (tau_vpf = 0.002 s, unified!)
J_vec  = linspace(0.25, 6.00, 25);
Dp_vec = linspace(0.50, 3.50, 25);
scr_cases = {'Strong (SCR=20, X/R=10)', 20.0, 10.0, 1500.0;
             'Weak (SCR=2.5, X/R=2.0)', 2.5,  2.0,  0.0;
             'Ultra-Weak (SCR=1.5, X/R=1.5)', 1.5, 1.5, 0.0};
lam_maps = cell(3,1);
max_eig_dq = zeros(3,1); max_res_dq = zeros(3,1); conv_cnt = zeros(3,1);
for c = 1:3
    SCR = scr_cases{c,2}; XR = scr_cases{c,3}; Qset = scr_cases{c,4};
    Zg = p.Zb/SCR; R_l = Zg/sqrt(1+XR^2); L_l = R_l*XR/p.wn;
    Lg_t = p.Lg + L_l; Rg_t = p.Rg + R_l;
    [xeq, res_inf, ok] = solve_dq10_eq(p, Lg_t, Rg_t, 4000.0, Qset, 1.0);
    max_res_dq(c) = res_inf;
    Lmap = zeros(25,25);
    for ij = 1:25
        for id = 1:25
            A10 = num_jac(@(x) dq10_rhs(x, p, Lg_t, Rg_t, 4000.0, Qset, 1.0, J_vec(ij)*p.J0, Dp_vec(id)*p.Dp0), xeq);
            Lmap(ij,id) = max(real(eig(A10)));
        end
    end
    lam_maps{c} = Lmap;
    max_eig_dq(c) = max(Lmap(:));
    conv_cnt(c) = double(ok) * 625;
    tee('  10-state Hurwitz [%s]: max Re(lam)=%.4f s^-1 | Newton res=%.2e | conv=%d/625\n', ...
        scr_cases{c,1}, max_eig_dq(c), res_inf, conv_cnt(c));
end

% 2) Scalar LCL eigenvalues (Raw VI, LPF-VI, LPF-VI + Strong Grid -> REPORTS max(lam_lpfg)!)
Rvi_arr = linspace(0, 45, 91);
lam_raw = zeros(size(Rvi_arr)); lam_lpf = zeros(size(Rvi_arr)); lam_lpfg = zeros(size(Rvi_arr));
Zg_s = p.Zb/20.0; Rl_s = Zg_s/sqrt(1+10.0^2); Ll_s = Rl_s*10.0/p.wn;
Lg_s = p.Lg + Ll_s; Rg_s = p.Rg + Rl_s;
for k = 1:numel(Rvi_arr)
    Rv = Rvi_arr(k);
    A_raw = [-(p.Rs+p.Rc)/p.Ls, (p.Rc-Rv)/p.Ls, -1/p.Ls;
              p.Rc/p.Lg, -(p.Rg+p.Rc)/p.Lg, 1/p.Lg;
              1/p.Cf, -1/p.Cf, 0];
    A_lpf = [-(p.Rs+p.Rc)/p.Ls, p.Rc/p.Ls, -1/p.Ls, -Rv/p.Ls;
              p.Rc/p.Lg, -(p.Rg+p.Rc)/p.Lg, 1/p.Lg, 0;
              1/p.Cf, -1/p.Cf, 0, 0;
              0, 1/p.tau_i, 0, -1/p.tau_i];
    A_lpfg = [-(p.Rs+p.Rc)/p.Ls, p.Rc/p.Ls, -1/p.Ls, -Rv/p.Ls;
               p.Rc/Lg_s, -(Rg_s+p.Rc)/Lg_s, 1/Lg_s, 0;
               1/p.Cf, -1/p.Cf, 0, 0;
               0, 1/p.tau_i, 0, -1/p.tau_i];
    lam_raw(k)  = max(real(eig(A_raw)));
    lam_lpf(k)  = max(real(eig(A_lpf)));
    lam_lpfg(k) = max(real(eig(A_lpfg)));
end
tee('  Scalar LCL Hurwitz (0-45 ohm): max(lam_raw)=%.2f | max(lam_lpf)=%.2f | max(lam_lpfg)=%.2f s^-1\n', ...
    max(lam_raw), max(lam_lpf), max(lam_lpfg));

% 3) SEPARATE Numerical Positive-Real Passivity Verification of PCC Admittance Y_conv(jw)
f_sw_vec = logspace(0, log10(7500), 4000);
s = 1j*2*pi*f_sw_vec;
Zs = p.Ls*s + p.Rs; Zc = p.Rc + 1./(p.Cf*s); Hl = 1./(1 + p.tau_i*s);
d_lbl = {'Continuous (0 Td)', 'Double-Update (1.0 Tsw)', 'Single-Update (1.5 Tsw)'};
d_mul = [0.0, 1.0, 1.5];
ReY_6 = zeros(3, numel(f_sw_vec));
Rvi_pass_max = zeros(3,1); min_ReY_6 = zeros(3,1); f_min_ReY = zeros(3,1);
for d = 1:3
    Hd = exp(-s * (d_mul(d)/p.fsw));
    rmax = 0.0;
    for Rv = linspace(0, 60, 121)
        Y = (Zs + Zc) ./ (Zc .* (Zs + Rv*Hl.*Hd));
        if min(real(Y)) >= 0.0, rmax = Rv; end
    end
    Y6 = (Zs + Zc) ./ (Zc .* (Zs + 6.0*Hl.*Hd));
    ReY_6(d,:) = real(Y6);
    [mn, imn] = min(real(Y6));
    Rvi_pass_max(d) = rmax; min_ReY_6(d) = mn; f_min_ReY(d) = f_sw_vec(imn);
    tee('  Passivity Y_conv(jw) [%s]: max passive Rvi=%.1f ohm | @6 ohm min Re(Y)=%.6f S @ %.1f Hz\n', ...
        d_lbl{d}, rmax, mn, f_sw_vec(imn));
end

T6 = table( ...
    {'dq10_Strong_SCR20'; 'dq10_Weak_SCR2p5'; 'dq10_UltraWeak_SCR1p5'; ...
     'LCL_RawVI_0to45'; 'LCL_LPFVI_0to45'; 'LCL_LPFVI_Grid_0to45'; ...
     'Y_Passivity_0Td'; 'Y_Passivity_1p0Tsw'; 'Y_Passivity_1p5Tsw'}, ...
    [max_eig_dq; max(lam_raw); max(lam_lpf); max(lam_lpfg); min_ReY_6], ...
    [max_res_dq; NaN; NaN; NaN; f_min_ReY], ...
    [NaN; NaN; NaN; NaN; NaN; NaN; Rvi_pass_max], ...
    'VariableNames', {'Check','Worst_Eig_or_MinReY','NewtonRes_or_fMinHz','MaxPassive_Rvi_Ohm'});

st = struct('J_vec',J_vec,'Dp_vec',Dp_vec,'lam_strong',lam_maps{1},'lam_weak',lam_maps{2}, ...
            'Rvi_arr',Rvi_arr,'lam_raw',lam_raw,'lam_lpf',lam_lpf,'lam_lpfg',lam_lpfg, ...
            'f_vec',f_sw_vec,'ReY_6',ReY_6,'d_lbl',{d_lbl});
end

function dx = dq10_rhs(x, p, Lg_t, Rg_t, Pset, Qset, en_Q, J, Dp)
isd=x(1); isq=x(2); igd=x(3); igq=x(4); vcd=x(5); vcq=x(6);
del=x(7); w=x(8); Mf=x(9); vpf=x(10);
ed = w*Mf*cos(del); eq = w*Mf*sin(del);
vpd = vcd + p.Rc*(isd - igd); vpq = vcq + p.Rc*(isq - igq);
vm = hypot(vpd, vpq);
P = 1.5*(ed*isd + eq*isq); Te = P/w; Q = 1.5*(eq*isd - ed*isq);
dx = [(ed - vpd - p.Rs*isd)/p.Ls + p.wn*isq;
      (eq - vpq - p.Rs*isq)/p.Ls - p.wn*isd;
      (vpd - p.Vr - Rg_t*igd)/Lg_t + p.wn*igq;
      (vpq - 0.0  - Rg_t*igq)/Lg_t - p.wn*igd;
      (isd - igd)/p.Cf + p.wn*vcq;
      (isq - igq)/p.Cf - p.wn*vcd;
      w - p.wn;
      (Pset/p.wn - Te - Dp*(w - p.wn))/J;
      (Qset - Q + en_Q*p.Dq*(p.Vr - vpf))/p.K_exc;
      (vm - vpf)/p.tau_vpf];  % <-- strictly 2 ms (matches Simulink core)
end

function [x, res_inf, ok] = solve_dq10_eq(p, Lg_t, Rg_t, Pset, Qset, en_Q)
x = [8.2; 0.0; 8.2; 0.0; p.Vr; 0.0; 0.05; p.wn; p.Mfif0; p.Vr];
f = dq10_rhs(x, p, Lg_t, Rg_t, Pset, Qset, en_Q, p.J0, p.Dp0);
res_inf = norm(f, inf);
for it = 1:50
    if res_inf < 1e-10, break; end
    Jm = num_jac(@(z) dq10_rhs(z, p, Lg_t, Rg_t, Pset, Qset, en_Q, p.J0, p.Dp0), x);
    dx = -(Jm \ f);
    alpha = 1.0;
    while alpha > 1e-3
        xt = x + alpha*dx;
        ft = dq10_rhs(xt, p, Lg_t, Rg_t, Pset, Qset, en_Q, p.J0, p.Dp0);
        if norm(ft, inf) < res_inf
            x = xt; f = ft; res_inf = norm(f, inf); break;
        end
        alpha = 0.5*alpha;
    end
end
ok = (res_inf < 1e-8);
end

function J = num_jac(fun, x)
n = numel(x); J = zeros(n,n);
for k = 1:n
    h = max(1e-7, 1e-6*abs(x(k)));
    xp = x; xp(k) = xp(k) + h;
    xm = x; xm(k) = xm(k) - h;
    J(:,k) = (fun(xp) - fun(xm))/(2*h);
end
end

%% =========================================================================
%  TD3 WEIGHT, ACTION SATURATION & DESKTOP MATLAB LATENCY AUDIT
%% =========================================================================
function T7 = audit_td3_and_latency(proj_dir, rS, rW, rSLG, rLVRT, tee)
w_file = fullfile(proj_dir, 'td3_5kw_native_best_weights.mat');
n_params = 0; lat_us = NaN;
if isfile(w_file)
    W = load(w_file);
    fn = fieldnames(W);
    for k = 1:numel(fn)
        if startsWith(fn{k}, 'net_')
            n_params = n_params + numel(W.(fn{k}));
        end
    end
    W0=double(W.net_0_weight); b0=double(W.net_0_bias(:));
    W1=double(W.net_1_weight(:)); b1=double(W.net_1_bias(:));
    W3=double(W.net_3_weight); b3=double(W.net_3_bias(:));
    W4=double(W.net_4_weight(:)); b4=double(W.net_4_bias(:));
    W6=double(W.net_6_weight); b6=double(W.net_6_bias(:));
    obs = zeros(8,1);
    % Warmup + 10,000 desktop MATLAB CPU forward passes
    for k = 1:200, td3_fwd(obs,W0,b0,W1,b1,W3,b3,W4,b4,W6,b6); end
    t0 = tic;
    for k = 1:10000, td3_fwd(obs,W0,b0,W1,b1,W3,b3,W4,b4,W6,b6); end
    lat_us = 1e6 * toc(t0) / 10000.0;
end
tee('  Weights file present: %d | Params: %d | Desktop MATLAB CPU latency (10k avg): %.2f us (NOT DSP HIL)\n', ...
    isfile(w_file), n_params, lat_us);

runs = {rS, rW, rSLG, rLVRT};
r_lbl = {'Strong SCR=20','Weak SCR=2.5','50% SLG Two-Tier','50% LVRT Two-Tier'};
n = 4;
J_min=zeros(n,1); J_med=zeros(n,1); J_max=zeros(n,1); sat_a1=zeros(n,1);
D_min=zeros(n,1); D_med=zeros(n,1); D_max=zeros(n,1); sat_a2=zeros(n,1);
for k = 1:n
    mk = (runs{k}.t >= 1.05);
    Js = runs{k}.J_sc(mk); Ds = runs{k}.Dp_sc(mk); Ar = runs{k}.a_raw(mk,:);
    J_min(k)=min(Js); J_med(k)=median(Js); J_max(k)=max(Js);
    D_min(k)=min(Ds); D_med(k)=median(Ds); D_max(k)=max(Ds);
    sat_a1(k)=100*mean(abs(Ar(:,1))>=0.99); sat_a2(k)=100*mean(abs(Ar(:,2))>=0.99);
    tee('  %-18s | J_sc=[%.2f / %.2f / %.2f] | Dp_sc=[%.2f / %.2f / %.2f] | sat(|a|>=0.99)=[%.1f%%, %.1f%%]\n', ...
        r_lbl{k}, J_min(k), J_med(k), J_max(k), D_min(k), D_med(k), D_max(k), sat_a1(k), sat_a2(k));
end
T7 = table(r_lbl(:), J_min, J_med, J_max, D_min, D_med, D_max, sat_a1, sat_a2, ...
    repmat(lat_us,n,1), repmat(n_params,n,1), ...
    'VariableNames', {'Run','Jsc_min','Jsc_med','Jsc_max','Dpsc_min','Dpsc_med','Dpsc_max', ...
                      'Sat_a1_pct','Sat_a2_pct','MATLAB_CPU_us','Actor_Params'});
end

function a = td3_fwd(obs, W0,b0,W1,b1,W3,b3,W4,b4,W6,b6)
z1 = W0*obs + b0; m1 = sum(z1)/128; g1 = ((z1-m1)./sqrt(sum((z1-m1).^2)/128+1e-5)).*W1 + b1;
h1 = g1./(1+exp(-g1));
z2 = W3*h1 + b3; m2 = sum(z2)/128; g2 = ((z2-m2)./sqrt(sum((z2-m2).^2)/128+1e-5)).*W4 + b4;
h2 = g2./(1+exp(-g2));
a = tanh(W6*h2 + b6);
end

%% =========================================================================
%  PUBLICATION PLOTTING HELPERS (PNG 300 DPI + Vector PDF)
%% =========================================================================
function plot_4way(res_c, labels, ttl, stem)
fig = figure('Color','w','Position',[60 60 1100 680],'Visible','off');
cols = [0.45 0.45 0.45; 0.85 0.45 0.10; 0.15 0.45 0.85; 0.05 0.60 0.30];
tl = tiledlayout(2,2,'Padding','compact','TileSpacing','compact');
title(tl, ttl, 'FontWeight','bold');
fields = {'f','P','V_dc','J_sc'};
ylbls  = {'Frequency (Hz)','Active Power (W)','DC-Link Voltage (V)','J_{sc}^{eff} (pu)'};
for s = 1:4
    nexttile; hold on; grid on; box on;
    for k = 1:4, plot(res_c{k}.t, res_c{k}.(fields{s}), 'Color', cols(k,:), 'LineWidth', 1.2); end
    ylabel(ylbls{s}); xlabel('Time (s)'); xlim([1.0 6.0]);
    if s==1, legend(labels, 'Location','best','FontSize',7); end
end
save_fig(fig, stem);
end

function plot_frt_ablation(res_c, labels, Ib_pk, stem)
fig = figure('Color','w','Position',[60 60 1100 620],'Visible','off');
tl = tiledlayout(2,2,'Padding','compact','TileSpacing','compact');
title(tl, 'Isolated Two-Tier FRT Ablation (t \in [4.95, 5.45] s)', 'FontWeight','bold');
for grp = 1:2
    idx = (grp-1)*4 + (1:4);
    grp_name = '50% SLG'; if grp==2, grp_name = '50% 3-Ph LVRT'; end
    nexttile; hold on; grid on; box on;
    for k = 1:4
        r = res_c{idx(k)}; m = (r.t>=4.95 & r.t<=5.45);
        plot(r.t(m), max(abs(r.i_s(m,:)),[],2)/Ib_pk, 'LineWidth', 1.2);
    end
    yline(2.0,'k--','2.0 pu'); ylabel('max |i_s| (pu)'); title([grp_name ' — Inverter Current i_s']);
    legend(labels(idx), 'FontSize', 6.5, 'Location','best');
    nexttile; hold on; grid on; box on;
    for k = 1:4
        r = res_c{idx(k)}; m = (r.t>=4.95 & r.t<=5.45);
        plot(r.t(m), max(abs(r.i_g(m,:)),[],2)/Ib_pk, 'LineWidth', 1.2);
    end
    yline(2.0,'k--','2.0 pu'); ylabel('max |i_g| (pu)'); title([grp_name ' — Grid Current i_g']);
end
save_fig(fig, stem);
end

function plot_fft(fr, stem)
fig = figure('Color','w','Position',[60 60 980 420],'Visible','off');
tiledlayout(1,2,'Padding','compact','TileSpacing','compact');
nexttile; bar(fr.T_bins.Harmonic_h, fr.T_bins.I_pct_of_IL); grid on;
xlabel('Harmonic Order h'); ylabel('% of Rated I_L');
title(sprintf('Hard-PWM 15 kHz: THD_{I,50}=%.2f%%, TDD_I=%.2f%%', fr.THD_I50, fr.TDD_I));
nexttile; semilogy(fr.f_hz, max(fr.Yi_pct, 1e-4)); grid on; xlim([0 18000]);
xlabel('Frequency (Hz)'); ylabel('Magnitude (% of I_1)');
title(sprintf('Wideband Spectrum (THD_{V,50}=%.2f%%)', fr.THD_V50));
save_fig(fig, stem);
end

function plot_cm(w, T4, stem)
fig = figure('Color','w','Position',[60 60 980 400],'Visible','off');
tiledlayout(1,2,'Padding','compact','TileSpacing','compact');
nexttile; semilogy(w.t*1e3, abs(w.flt)+1e-4, 'r', w.t*1e3, abs(w.nl)+1e-4, 'b'); grid on;
xlabel('Window Time (ms)'); ylabel('|i_{cm}| (mA)'); legend('Floating','Neutral-Leg');
title('Co-Simulated CM Leakage (Model-Based)');
nexttile; barh(T4.NeutralLeg_RMS_mA); set(gca,'XScale','log','YTick',1:height(T4),'YTickLabel',T4.Corner);
xline(30,'--','30 mA'); xline(300,'r-','300 mA'); grid on;
xlabel('i_{cm,RMS} (mA)'); title('Neutral-Leg Non-Ideal Sensitivity');
save_fig(fig, stem);
end

function plot_stability_passivity(st, stem)
fig = figure('Color','w','Position',[60 60 1180 400],'Visible','off');
tiledlayout(1,3,'Padding','compact','TileSpacing','compact');
nexttile; imagesc(st.Dp_vec, st.J_vec, st.lam_strong); set(gca,'YDir','normal'); colorbar;
xlabel('D_{p,sc}'); ylabel('J_{sc}'); title('10-State Hurwitz (SCR=20, 2 ms v_{pf})');
nexttile; plot(st.Rvi_arr, st.lam_raw,'r', st.Rvi_arr, st.lam_lpf,'b', st.Rvi_arr, st.lam_lpfg,'g--','LineWidth',1.3);
yline(0,'k:'); grid on; xlabel('R_{vi} (\Omega)'); ylabel('max Re(\lambda) (s^{-1})');
legend('Raw VI','LPF-VI','LPF-VI+Grid','Location','best'); title('Scalar LCL Eigenvalues (Hurwitz)');
nexttile; semilogx(st.f_vec, st.ReY_6(1,:),'b', st.f_vec, st.ReY_6(2,:),'g', st.f_vec, st.ReY_6(3,:),'r','LineWidth',1.3);
yline(0,'k:'); grid on; xlabel('Frequency (Hz)'); ylabel('Re\{Y_{conv}(j\omega)\} (S)');
legend(st.d_lbl,'Location','best'); title('Numerical Passivity (R_{vi}=6 \Omega)');
save_fig(fig, stem);
end

function save_fig(fig, stem)
exportgraphics(fig, [stem '.png'], 'Resolution', 300);
exportgraphics(fig, [stem '.pdf'], 'ContentType', 'vector');
close(fig);
end

function tee_print(fid, fmt, varargin)
fprintf(fmt, varargin{:});
fprintf(fid, fmt, varargin{:});
end
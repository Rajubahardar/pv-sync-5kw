function run_pass2_sweeps()
% PASS 2A: Expanded SCR, Fault Sag-Depth, Non-Ideal CM, and 15 kHz Discrete Passivity
clc;
t_all = tic;
base_dir = fileparts(mfilename('fullpath'));
v6_file  = which('run_optionC_5kw_v6.m');
assert(~isempty(v6_file), 'run_optionC_5kw_v6.m not found on MATLAB path.');

S = load(fullfile(base_dir, 'sim_cache.mat'));
p = S.p;
if ~isfield(p, 'W') && isfield(S, 'W'), p.W = S.W; end

%% 0. Auto-extract parameterized sim_5kw_emt_p2.m (exact solver, zero edits to v6)
L = splitlines(fileread(v6_file));
s1 = find(startsWith(strtrim(L), 'function res = sim_5kw_emt('), 1);
s2 = find(startsWith(strtrim(L), 'function [T4, cm] = run_common_mode_test('), 1);
assert(~isempty(s1) && ~isempty(s2) && s2 > s1, 'Could not locate sim_5kw_emt block.');
L_sub = L(s1:s2-1);
L_sub{1} = strrep(L_sub{1}, 'sim_5kw_emt(', 'sim_5kw_emt_p2(');
sub_txt = strjoin(L_sub, newline);

old_flt = sprintf([ ...
    '        if strcmp(fault_type, ''slg50'')\n' ...
    '            sag(1) = 0.50;\n' ...
    '        elseif strcmp(fault_type, ''lvrt50'')\n' ...
    '            sag(:) = 0.50;']);
new_flt = sprintf([ ...
    '        if startsWith(fault_type, ''slg'')\n' ...
    '            sag(1) = 1.0 - str2double(fault_type(4:end))/100.0;\n' ...
    '        elseif startsWith(fault_type, ''lvrt'')\n' ...
    '            sag(:) = 1.0 - str2double(fault_type(5:end))/100.0;']);
assert(contains(sub_txt, old_flt), 'Fault-injection pattern mismatch in run_optionC_5kw_v6.m.');
sub_txt = strrep(sub_txt, old_flt, new_flt);

p2_helper = fullfile(fileparts(v6_file), 'sim_5kw_emt_p2.m');
fid = fopen(p2_helper, 'w'); fwrite(fid, sub_txt, 'char'); fclose(fid);
rehash;
fprintf('[OK] Extracted exact parameterized solver -> %s\n', p2_helper);

%% =========================================================================
%  SWEEP A: EXPANDED SCR GENERALIZATION (SCR = 1.5, 2.0, 2.5, 5.0, 10, 20)
%  =========================================================================
fprintf('\n=== SWEEP A: EXPANDED GRID STRENGTH (SCR = 1.5 .. 20) ===\n');
% {SCR, XR, Qstep, droop_always, cache_tag}
scr_cfg = {
    1.5,  1.5,    0.0, true,  'run';
    2.0,  1.8,    0.0, true,  'run';
    2.5,  2.0,    0.0, true,  'weak';
    5.0,  4.0,    0.0, true,  'run';
   10.0,  7.0, 1500.0, false, 'run';
   20.0, 10.0, 1500.0, false, 'strong';
};

nA = size(scr_cfg, 1);
A_scr = zeros(nA,1); A_xr = zeros(nA,1); A_eig = zeros(nA,1);
A_df_fix = zeros(nA,1); A_df_td3 = zeros(nA,1); A_df_red = zeros(nA,1);
A_rc_fix = zeros(nA,1); A_rc_td3 = zeros(nA,1); A_rc_red = zeros(nA,1);
A_vdc_td3 = zeros(nA,1); A_vpu_td3 = zeros(nA,1);

for i = 1:nA
    SCR = scr_cfg{i,1}; XR = scr_cfg{i,2}; Qst = scr_cfg{i,3}; drp = scr_cfg{i,4}; tag = scr_cfg{i,5};
    A_scr(i) = SCR; A_xr(i) = XR;
    A_eig(i) = worst_dq10_eig(p, SCR, XR, 4000.0, Qst, 1);

    if strcmp(tag, 'strong')
        r_fix = S.res_s{1}; r_td3 = S.res_s{4};
    elseif strcmp(tag, 'weak')
        r_fix = S.res_w{1}; r_td3 = S.res_w{4};
    else
        r_fix = sim_5kw_emt_p2(p, SCR, XR, 'fixed',      'none', true, Qst, drp, false);
        r_td3 = sim_5kw_emt_p2(p, SCR, XR, 'td3_shield', 'none', true, Qst, drp, false);
    end

    A_df_fix(i)  = r_fix.kpi.Max_df_Hz;
    A_df_td3(i)  = r_td3.kpi.Max_df_Hz;
    A_df_red(i)  = 100*(1 - A_df_td3(i)/A_df_fix(i));
    A_rc_fix(i)  = r_fix.kpi.Max_RoCoF_Hz_s;
    A_rc_td3(i)  = r_td3.kpi.Max_RoCoF_Hz_s;
    A_rc_red(i)  = 100*(1 - A_rc_td3(i)/A_rc_fix(i));
    A_vdc_td3(i) = r_td3.kpi.Max_dVdc_V;
    A_vpu_td3(i) = r_td3.Vpcc_ss_pu;

    fprintf('  SCR=%4.1f (X/R=%4.1f) | maxRe(lam)=%+6.3f | df: %.4f->%.4f (-%.1f%%) | RoCoF: %.2f->%.2f (-%.1f%%) | dVdc=%.2fV | Vpcc=%.4fpu\n', ...
        SCR, XR, A_eig(i), A_df_fix(i), A_df_td3(i), A_df_red(i), A_rc_fix(i), A_rc_td3(i), A_rc_red(i), A_vdc_td3(i), A_vpu_td3(i));
end
T_scr = table(A_scr, A_xr, A_eig, A_df_fix, A_df_td3, A_df_red, A_rc_fix, A_rc_td3, A_rc_red, A_vdc_td3, A_vpu_td3, ...
    'VariableNames', {'SCR','XR','Worst_ReLam','df_Fixed_Hz','df_TD3_Hz','df_Red_pct','RoCoF_Fixed','RoCoF_TD3','RoCoF_Red_pct','dVdc_max_V','Vpcc_ss_pu'});

%% =========================================================================
%  SWEEP B: FAULT SAG-DEPTH SWEEP (30%, 50%, 70% SLG & 3-PH LVRT)
%  =========================================================================
fprintf('\n=== SWEEP B: FAULT SAG-DEPTH SWEEP (30%%, 50%%, 70%% SLG & LVRT) ===\n');
% {Label, fault_type, frt_on, cache_idx (0 = run)}
flt_cfg = {
    '30% SLG (FRT OFF)',       'slg30',  false, 0;
    '30% SLG (VI-FRT+Shield)', 'slg30',  true,  0;
    '50% SLG (FRT OFF)',       'slg50',  false, 1;
    '50% SLG (VI-FRT+Shield)', 'slg50',  true,  2;
    '70% SLG (FRT OFF)',       'slg70',  false, 0;
    '70% SLG (VI-FRT+Shield)', 'slg70',  true,  0;
    '30% LVRT (FRT OFF)',      'lvrt30', false, 0;
    '30% LVRT (VI-FRT+Shield)','lvrt30', true,  0;
    '50% LVRT (FRT OFF)',      'lvrt50', false, 3;
    '50% LVRT (VI-FRT+Shield)','lvrt50', true,  4;
    '70% LVRT (FRT OFF)',      'lvrt70', false, 0;
    '70% LVRT (VI-FRT+Shield)','lvrt70', true,  0;
};

nB = size(flt_cfg, 1);
B_lbl = flt_cfg(:,1);
B_ipk = zeros(nB,1); B_ipu = zeros(nB,1); B_fmin = zeros(nB,1);
B_df = zeros(nB,1); B_dvdc = zeros(nB,1); B_vdc_rms = zeros(nB,1); B_rec = zeros(nB,1);

for i = 1:nB
    ft = flt_cfg{i,2}; fon = flt_cfg{i,3}; cidx = flt_cfg{i,4};
    if cidx > 0
        r = S.res_f{cidx};
    else
        r = sim_5kw_emt_p2(p, 20.0, 10.0, 'td3_shield', ft, fon, 1500.0, true, false);
    end
    B_ipk(i) = r.kpi.I_fault_pk_A;
    B_ipu(i) = B_ipk(i) / p.Ib_pk;
    m_flt = (r.t >= 4.95 & r.t <= 5.95);
    B_fmin(i) = min(r.f(m_flt));
    B_df(i)   = max(abs(r.f(m_flt) - p.fn));
    B_dvdc(i) = max(abs(r.Vdc(m_flt) - p.Vdc_ref));
    B_vdc_rms(i) = sqrt(mean((r.Vdc(m_flt) - p.Vdc_ref).^2));
    % Post-fault recovery check at t in [5.85, 5.95] s
    m_rec = (r.t >= 5.85 & r.t <= 5.95);
    B_rec(i) = double(max(abs(r.f(m_rec) - p.fn)) < 0.05 && max(abs(r.Vdc(m_rec) - p.Vdc_ref)) < 5.0);

    fprintf('  %-24s | Ipk=%5.2f A (%4.2f pu) | df=%.4f Hz | fmin=%.3f Hz | dVdc=%6.2f V (%.1f%%) | Rec=%d\n', ...
        B_lbl{i}, B_ipk(i), B_ipu(i), B_df(i), B_fmin(i), B_dvdc(i), 100*B_dvdc(i)/p.Vdc_ref, B_rec(i));
end
T_flt = table(B_lbl, B_ipk, B_ipu, B_fmin, B_df, B_dvdc, B_vdc_rms, B_rec, ...
    'VariableNames', {'Scenario','Ipk_A','Ipk_pu','fmin_Hz','df_max_Hz','dVdc_max_V','Vdc_RMSE_V','Recovered'});

%% =========================================================================
%  SWEEP C: NON-IDEAL COMMON-MODE SENSITIVITY & NEUTRAL-LEG CURRENT STRESS
%  =========================================================================
fprintf('\n=== SWEEP C: NON-IDEAL COMMON-MODE SENSITIVITY (DIN VDE 0126-1-1) ===\n');
ref_cm = S.res_s{4};
% {Case, unbal, cap_mis, t_dead_us, L_bond_uH, R_bond_ohm, C_pvg_nF, R_gnd_ohm}
cm_cfg = {
    'Ideal Matched (Baseline)',        0.05, 0.00, 0.0,  0.0, 0.00,  500,  5.0;
    'Split-Cap Mismatch (+/-10%)',     0.05, 0.10, 0.0,  0.0, 0.00,  500,  5.0;
    'High Unbalance (15%) + +/-10% C', 0.15, 0.10, 0.0,  0.0, 0.00,  500,  5.0;
    'Dead-Time (1.5 us) + 5 uH Bond',  0.05, 0.00, 1.5,  5.0, 0.05,  500,  5.0;
    'Dead-Time (2.0 us) + 20 uH Bond', 0.10, 0.10, 2.0, 20.0, 0.10,  500,  5.0;
    'High Stray Cap (C_pv,g = 1 uF)',  0.10, 0.10, 2.0, 20.0, 0.10, 1000,  5.0;
    'Worst-Case Corner (1uF, 1 Ohm)',  0.15, 0.10, 2.0, 20.0, 0.10, 1000,  1.0;
};

nC = size(cm_cfg, 1);
C_lbl = cm_cfg(:,1);
C_rms_ss = zeros(nC,1); C_rms_full = zeros(nC,1); C_pk = zeros(nC,1);
C_iln_rms = zeros(nC,1); C_iln_pk = zeros(nC,1); C_dv_cap = zeros(nC,1);

for i = 1:nC
    out_cm = eval_nonideal_cm(p, ref_cm, cm_cfg{i,2:8});
    C_rms_ss(i)   = out_cm.icm_rms_ss;
    C_rms_full(i) = out_cm.icm_rms_full;
    C_pk(i)       = out_cm.icm_pk;
    C_iln_rms(i)  = out_cm.iln_rms;
    C_iln_pk(i)   = out_cm.iln_pk;
    C_dv_cap(i)   = out_cm.dv_cap_pk;
    fprintf('  %-32s | i_cm(20-40ms)=%6.3f mA (full %6.3f, pk %6.2f) | i_Ln=%.2f/%.2f A (RMS/pk) | |v_t-v_b|=%.2f V | VDE=%s\n', ...
        C_lbl{i}, C_rms_ss(i), C_rms_full(i), C_pk(i), C_iln_rms(i), C_iln_pk(i), C_dv_cap(i), ...
        ternary_str(C_rms_ss(i) < 300.0, 'PASS', 'FAIL'));
end
T_cm = table(C_lbl, C_rms_ss, C_rms_full, C_pk, C_iln_rms, C_iln_pk, C_dv_cap, ...
    'VariableNames', {'Case','icm_RMS_ss_mA','icm_RMS_full_mA','icm_pk_mA','iLn_RMS_A','iLn_pk_A','dVcap_pk_V'});

%% =========================================================================
%  SWEEP D: DISCRETE-TIME 15 kHz PASSIVITY DATA (STRONG & WEAK GRID)
%  =========================================================================
fprintf('\n=== SWEEP D: DISCRETE-TIME 15 kHz PASSIVITY (STRONG + WEAK) ===\n');
Tsw = 1/p.fsw; f_vec = logspace(-1, log10(p.fsw/2), 15000); s = 1j*2*pi*f_vec;
Zs = p.Rs + s*p.Ls; Zg = p.Rg + s*p.Lg; Zc = p.Rc + 1./(s*p.Cf);
z = exp(s*Tsw); a = Tsw/(2*1e-3);
H_d = (a*(1+1./z))./((1+a)+(a-1)./z); H_c = 1./(1+s*1e-3); G_z = (1-exp(-s*Tsw))./(s*Tsw);

% Store passivity curves at R_vi = 6.0 (operating), 25.0, 35.0, 45.0 Ohm
pass2_disc = struct();
pass2_disc.f = f_vec;
pass2_disc.R_list = [6.0, 15.0, 25.0, 35.0, 45.0];
for k = 1:numel(pass2_disc.R_list)
    R = pass2_disc.R_list(k);
    pass2_disc.ReY_cont(k,:) = real(1 ./ (Zg + Zc.*(Zs + R*H_c)./(Zs + Zc)));
    pass2_disc.ReY_d10(k,:)  = real(1 ./ (Zg + Zc.*(Zs + R*H_d.*exp(-s*0.5*Tsw).*G_z)./(Zs + Zc)));
    pass2_disc.ReY_d15(k,:)  = real(1 ./ (Zg + Zc.*(Zs + R*H_d.*exp(-s*1.0*Tsw).*G_z)./(Zs + Zc)));
    pass2_disc.ReY_raw(k,:)  = real(1 ./ (Zg + Zc.*(Zs + R*exp(-s*1.0*Tsw).*G_z)./(Zs + Zc)));
end
% Check weak-grid (SCR=2.5) closed-loop passivity with line impedance included
Zg_w = (p.Zb/2.5)/sqrt(1+2.0^2); Lg_w = Zg_w*2.0/p.wn;
Z_tot_w = Zg + Zg_w + s*Lg_w + Zc.*(Zs + 6.0*H_d.*exp(-s*1.0*Tsw).*G_z)./(Zs + Zc);
fprintf('  Weak-grid (SCR=2.5) + 1.5Tsw @ Rvi=6 Ohm: min Re(Y_tot)=%+.4f mS | min Re(Z_tot)=%+.4f Ohm\n', ...
    min(real(1./Z_tot_w))*1e3, min(real(Z_tot_w)));

save(fullfile(base_dir, 'pass2_audit_results.mat'), 'T_scr', 'T_flt', 'T_cm', 'pass2_disc');
writetable(T_scr, fullfile(base_dir, 'table_pass2_scr_sweep.csv'));
writetable(T_flt, fullfile(base_dir, 'table_pass2_sag_sweep.csv'));
writetable(T_cm,  fullfile(base_dir, 'table_pass2_cm_sensitivity.csv'));
fprintf('\n[DONE] Pass 2A completed in %.1f s -> %s\n', toc(t_all), fullfile(base_dir, 'pass2_audit_results.mat'));
end

function out = eval_nonideal_cm(p, ref, unbal, cap_mis, t_dead_us, L_bond_uH, R_bond, C_pvg_nF, R_gnd)
Ts = p.Ts; N = size(ref.cm_sw, 1);
C_pvg = C_pvg_nF * 1e-9;
L_cm  = (p.Ls + p.Lg) / 3.0;
R_cm  = (p.Rs + p.Rg) / 3.0 + R_gnd;
A_cm  = [-R_cm/L_cm, -1/L_cm; 1/C_pvg, 0];
B_cm  = [1/L_cm; 0];
Minv  = inv(eye(2) - 0.5*Ts*A_cm);
Ad = Minv*(eye(2) + 0.5*Ts*A_cm); Bd = Minv*(Ts*B_cm);

C_top = p.C_half * (1.0 + cap_mis);
C_bot = p.C_half * (1.0 - cap_mis);
Ln = 2.0e-3; Rn = 0.1;
v_top = 0.5*p.Vdc_ref; v_bot = 0.5*p.Vdc_ref;
i_ln = 0; x2 = [0; 0]; dv_cm_prev = 0; i_N_prev = 0;
L_bond = L_bond_uH * 1e-6;
dt_frac = (t_dead_us * 1e-6) * p.fsw;

icm = zeros(N,1); iln = zeros(N,1); dv_cap = zeros(N,1);
for k = 1:N
    t = (k-1)*Ts;
    i_N = unbal * ref.cm_is(k,1) + sum(ref.cm_is(k,:));
    % Dead-time zero-sequence voltage error on 3 phase legs (acts across neutral return)
    v_dt_cm = -(p.Vdc_ref / 3.0) * dt_frac * sum(sign(ref.cm_is(k,:)));
    % Neutral-leg balancing loop with dead-time duty perturbation
    d_n = min(0.95, max(0.05, 0.5 + 0.08*(v_bot - v_top) - 0.01*i_ln - dt_frac*sign(i_ln)));
    tri = mod(t * p.fsw, 1.0);
    vn_sw = (double(d_n >= tri) - 0.5) * (v_top + v_bot);
    i_ln = i_ln + Ts * (vn_sw - Rn*i_ln) / Ln;
    % Split-cap update including DC-bus ripple charging (exposes C_top ~= C_bot mismatch)
    i_dc_rip = 0.35 * sin(2*pi*100*t) + 0.60 * sin(2*pi*p.fsw*t);
    v_top = v_top + Ts * (i_dc_rip - 0.5*(i_N - i_ln)) / C_top;
    v_bot = v_bot + Ts * (i_dc_rip + 0.5*(i_N - i_ln)) / C_bot;
    % Common-mode excitation: midpoint drift + bonding impedance drop + dead-time residual
    diN_dt = (i_N - i_N_prev) / Ts; i_N_prev = i_N;
    v_bond = R_bond * i_N + L_bond * diN_dt;
    % Residual high-frequency dead-time coupling attenuated by neutral-to-earth return ratio
    v_dt_res = (R_bond / max(R_bond + R_gnd, 1e-3)) * v_dt_cm;
    dv_cm = (-v_bot + 0.5*p.Vdc_ref) + v_bond + v_dt_res;
    x2 = Ad*x2 + Bd * (0.5*(dv_cm + dv_cm_prev));
    dv_cm_prev = dv_cm;
    if k > 1, icm(k) = x2(1); end
    iln(k) = i_ln;
    dv_cap(k) = abs(v_top - v_bot);
end
t_ms = (0:N-1)' * Ts * 1e3;
idx_ss = (t_ms >= 20.0 & t_ms <= 40.0);
out.icm_rms_ss   = rms(icm(idx_ss)) * 1e3;
out.icm_rms_full = rms(icm) * 1e3;
out.icm_pk       = max(abs(icm(idx_ss))) * 1e3;
out.iln_rms      = rms(iln(idx_ss));
out.iln_pk       = max(abs(iln(idx_ss)));
out.dv_cap_pk    = max(dv_cap(idx_ss));
end

function w_max = worst_dq10_eig(p, SCR, XR, P0, Q0, drp)
% Exact 10-state linearized audit over 25x25 (J, Dp) action space
Zg = p.Zb / SCR; Rl = Zg / sqrt(1 + XR^2); Ll = (Rl * XR) / p.wn;
Lgt = p.Lg + Ll; Rgt = p.Rg + Rl;
% Solve equilibrium at nominal (J0, Dp0) via damped Newton
x = [0.05; p.wn; p.Mfif0; P0/(1.5*p.Vr); 0; P0/(1.5*p.Vr); 0; p.Vr; 0; p.Vr];
for it = 1:80
    f0 = dq10_f(x, p, Lgt, Rgt, P0, Q0, drp, p.J0, p.Dp0);
    if max(abs(f0)) < 1e-10, break; end
    J = dq10_J(x, p, Lgt, Rgt, P0, Q0, drp, p.J0, p.Dp0);
    dx = -(J \ f0);
    x = x + 0.6 * dx;
end
Jv = linspace(0.25, 6.0, 25); Dv = linspace(0.50, 3.50, 25);
w_max = -inf;
for ij = 1:25
    for id = 1:25
        Jm = dq10_J(x, p, Lgt, Rgt, P0, Q0, drp, Jv(ij)*p.J0, Dv(id)*p.Dp0);
        w_max = max(w_max, max(real(eig(Jm))));
    end
end
end

function f = dq10_f(x, p, Lgt, Rgt, P0, Q0, drp, J_e, Dp_e)
del=x(1); w=x(2); Mf=x(3); isd=x(4); isq=x(5); igd=x(6); igq=x(7); vcd=x(8); vcq=x(9); vpf=x(10);
ed = w*Mf*cos(del); eq = w*Mf*sin(del);
vpd = vcd + p.Rc*(isd - igd); vpq = vcq + p.Rc*(isq - igq);
vpcc = sqrt(vpd^2 + vpq^2 + 1e-12);
Te = 1.5*Mf*(isd*cos(del) + isq*sin(del));
Q  = -1.5*w*Mf*(-isd*sin(del) + isq*cos(del));
f = [w - p.wn;
     (P0/p.wn - Te - Dp_e*(w - p.wn)) / J_e;
     (Q0 - Q + drp*p.Dq*(p.Vr - vpf)) / p.K_exc;
     (ed - vpd - p.Rs*isd)/p.Ls + p.wn*isq;
     (eq - vpq - p.Rs*isq)/p.Ls - p.wn*isd;
     (vpd - p.Vr - Rgt*igd)/Lgt + p.wn*igq;
     (vpq - Rgt*igq)/Lgt - p.wn*igd;
     (isd - igd)/p.Cf + p.wn*vcq;
     (isq - igq)/p.Cf - p.wn*vcd;
     (vpcc - vpf)/0.030];
end

function Jm = dq10_J(x, p, Lgt, Rgt, P0, Q0, drp, J_e, Dp_e)
n = numel(x); Jm = zeros(n,n); eps0 = 1e-6;
for j = 1:n
    h = eps0 * max(1.0, abs(x(j)));
    xp = x; xm = x; xp(j) = xp(j)+h; xm(j) = xm(j)-h;
    Jm(:,j) = (dq10_f(xp,p,Lgt,Rgt,P0,Q0,drp,J_e,Dp_e) - dq10_f(xm,p,Lgt,Rgt,P0,Q0,drp,J_e,Dp_e)) / (2*h);
end
end

function s = ternary_str(cond, a, b)
if cond, s = a; else, s = b; end
end
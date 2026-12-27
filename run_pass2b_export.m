function run_pass2b_export()
% PASS 2B: Promote conditional-integration anti-windup, export vector PDFs,
% and print exact TD3 hyperparameters for main_v9.tex.
close all; clc;
base_dir = fileparts(mfilename('fullpath'));
sim_file = fullfile(base_dir, 'sim_5kw_emt_p2.m');
assert(isfile(sim_file), 'Missing %s', sim_file);

%% 1) Promote conditional-integration anti-windup into sim_5kw_emt_p2.m
txt = fileread(sim_file);
sep = sprintf('\n');
if contains(txt, sprintf('\r\n')), sep = sprintf('\r\n'); end
L = splitlines(txt);

if any(contains(L, 'PASS2B_COND_INT_AW'))
    fprintf('[SKIP] Anti-windup already promoted in %s\n', sim_file);
else
    idx_old = find(contains(L, 'if ~(V_dc > 1.05') & contains(L, 'err_dc < 0'), 1);
    idx_preq = find(contains(L, 'P_req') & contains(L, 'p.Kp_dc') & contains(L, 'p.Ki_dc'), 1);
    assert(~isempty(idx_old) && ~isempty(idx_preq) && idx_preq > idx_old, ...
        'Could not uniquely locate anti-windup block (check sim_5kw_emt_p2.m lines 245-268).');

    % Detect exact feedforward variable name (P_act_lp or P_lp)
    tok = regexp(L{idx_preq}, 'max\(0\.0,\s*([A-Za-z0-9_]+)\s*\+\s*p\.Kp_dc', 'tokens', 'once');
    assert(~isempty(tok), 'Could not parse P_req line: %s', L{idx_preq});
    ff_var = tok{1};

    % Locate matching 'end' line of the old if-block
    idx_end = idx_old + 1;
    while idx_end <= idx_preq && ~strcmp(strtrim(L{idx_end}), 'end')
        idx_end = idx_end + 1;
    end
    assert(idx_end < idx_preq, 'Could not find end of old anti-windup if-block.');

    copyfile(sim_file, fullfile(base_dir, 'sim_5kw_emt_p2_pre_aw.m'));
    fprintf('--- Replacing lines %d-%d (feedforward var: %s) ---\n', idx_old, idx_preq, ff_var);
    for k = idx_old:idx_preq, fprintf('  OLD %3d: %s\n', k, L{k}); end

    new_aw = {
        '        % PASS2B_COND_INT_AW: Conditional-integration anti-windup (both rails)'
        '        P_max_dc = 1.03 * p.P_mpp0 * (G_irr / 1000.0);'
        sprintf('        P_unsat  = %s + p.Kp_dc * err_dc + p.Ki_dc * int_dc;', ff_var)
        '        sat_hi   = (P_unsat >= P_max_dc) && (err_dc > 0);'
        '        sat_lo   = (P_unsat <= 0.0)      && (err_dc < 0);'
        '        if ~(sat_hi || sat_lo)'
        '            int_dc = min(15.0, max(-15.0, int_dc + Ts * err_dc));'
        '        end'
        sprintf('        P_req  = min(P_max_dc, max(0.0, %s + p.Kp_dc * err_dc + p.Ki_dc * int_dc));', ff_var)
    };
    % Keep any lines strictly between old end and P_req (if any)
    mid = {};
    if idx_preq - idx_end > 1, mid = L(idx_end+1 : idx_preq-1); end
    L_new = [L(1:idx_old-1); new_aw; mid; L(idx_preq+1:end)];

    fid = fopen(sim_file, 'wb');
    assert(fid ~= -1, 'Cannot open %s for writing.', sim_file);
    fprintf(fid, '%s', strjoin(L_new, sep));
    fclose(fid);
    addpath(base_dir); rehash;
    fprintf('[OK] Backup -> sim_5kw_emt_p2_pre_aw.m | Updated -> sim_5kw_emt_p2.m\n');
end

%% 2) Load cached plant & Pass 2A tables
addpath(base_dir);
S = load(fullfile(base_dir, 'sim_cache.mat'), 'p');
p = S.p;
P2A = load(fullfile(base_dir, 'pass2_audit_results.mat'), 'T_scr', 'T_cm', 'pass2_disc');

%% 3) Re-run Sweep B (12 rows) with promoted anti-windup solver
flt_cfg = {
    '30% SLG (FRT OFF)',        'slg30',  false;
    '30% SLG (VI-FRT+Shield)',  'slg30',  true;
    '50% SLG (FRT OFF)',        'slg50',  false;
    '50% SLG (VI-FRT+Shield)',  'slg50',  true;
    '70% SLG (FRT OFF)',        'slg70',  false;
    '70% SLG (VI-FRT+Shield)',  'slg70',  true;
    '30% LVRT (FRT OFF)',       'lvrt30', false;
    '30% LVRT (VI-FRT+Shield)', 'lvrt30', true;
    '50% LVRT (FRT OFF)',       'lvrt50', false;
    '50% LVRT (VI-FRT+Shield)', 'lvrt50', true;
    '70% LVRT (FRT OFF)',       'lvrt70', false;
    '70% LVRT (VI-FRT+Shield)', 'lvrt70', true;
};
nB = size(flt_cfg, 1);
res_b = cell(nB, 1);
ipk = zeros(nB,1); ipu = zeros(nB,1); v_min = zeros(nB,1); v_max = zeros(nB,1);
f_min = zeros(nB,1); f_max = zeros(nB,1); dv_pk = zeros(nB,1); v_rms = zeros(nB,1);
rec_dv = zeros(nB,1); rec_ok = zeros(nB,1);

fprintf('\n=== PASS 2B SWEEP B (PROMOTED ANTI-WINDUP) ===\n');
for i = 1:nB
    r = sim_5kw_emt_p2(p, 20.0, 10.0, 'td3_shield', flt_cfg{i,2}, flt_cfg{i,3}, 1500.0, true, false);
    res_b{i} = r;
    m_flt = (r.t >= 4.95 & r.t <= 5.95);
    m_rec = (r.t >= 5.85 & r.t <= 5.95);
    ipk(i)    = r.kpi.I_fault_pk_A;
    ipu(i)    = ipk(i) / p.Ib_pk;
    v_min(i)  = min(r.Vdc(m_flt));
    v_max(i)  = max(r.Vdc(m_flt));
    dv_pk(i)  = max(abs(r.Vdc(m_flt) - p.Vdc_ref));
    v_rms(i)  = sqrt(mean((r.Vdc(m_flt) - p.Vdc_ref).^2));
    f_min(i)  = min(r.f(m_flt));
    f_max(i)  = max(r.f(m_flt));
    rec_dv(i) = max(abs(r.Vdc(m_rec) - p.Vdc_ref));
    rec_ok(i) = double(max(abs(r.f(m_rec) - p.fn)) < 0.05 && rec_dv(i) < 5.0);
end
T_flt_v2 = table(flt_cfg(:,1), ipk, ipu, v_min, v_max, dv_pk, v_rms, f_min, f_max, rec_dv, rec_ok, ...
    'VariableNames', {'Scenario','Ipk_A','Ipk_pu','Vdc_min','Vdc_max','dVdc_max','Vdc_RMSE','f_min','f_max','rec_dV','Rec'});
disp(T_flt_v2);
writetable(T_flt_v2, fullfile(base_dir, 'table_pass2b_sweepB_aw.csv'));
save(fullfile(base_dir, 'pass2b_results.mat'), 'T_flt_v2', 'res_b', '-v7.3');

%% 4) Export IEEE Vector PDFs + 300-DPI PNGs
set(groot, 'defaultAxesFontName', 'Times New Roman', 'defaultTextFontName', 'Times New Roman');
export_fig3_aw(res_b{3}, res_b{4}, res_b{9}, res_b{10}, p, ...
    fullfile(base_dir, 'fig3_5kw_slg_and_lvrt_frt_v7'));
export_fig7_disc_passivity(p, fullfile(base_dir, 'fig7_pass2_discrete_passivity'));
export_fig8_scr_cm(P2A.T_scr, P2A.T_cm, fullfile(base_dir, 'fig8_pass2_scr_and_cm_summary'));

%% 5) Print unprinted TD3 hyperparameters from train_td3_5kw_native.m
td3_f = 'train_td3_5kw_native.m';
if isfile(td3_f)
    fprintf('\n=== TD3 HYPERPARAMETER AUDIT (%s) ===\n', td3_f);
    Lt = splitlines(fileread(td3_f));
    kw = {'rng','seed','lr','alpha','adam','batch','buf','cap','replay', ...
          'gamma','tau','delay','noise','clip','sigma','eps','num_ep','max_ep', ...
          'dt_rl','sub','warmup','start_learn','grad'};
    for k = 1:numel(Lt)
        if contains(Lt{k}, kw, 'IgnoreCase', true)
            fprintf('  %3d: %s\n', k, Lt{k});
        end
    end
else
    fprintf('\n[WARN] %s not found in current folder (%s)\n', td3_f, pwd);
end
fprintf('\n[DONE] Pass 2B exports saved in %s\n', base_dir);
end

% ==================== LOCAL PLOTTING HELPERS ====================
function export_fig3_aw(slg_off, slg_on, lv_off, lv_on, p, out_stem)
fig = figure('Color','w','Units','inches','Position',[1 1 7.16 4.35]);
tl = tiledlayout(fig, 3, 2, 'TileSpacing','compact', 'Padding','compact');
cases = {slg_off, slg_on, '50% SLG Fault (t = 5.0–5.3 s)'; ...
         lv_off,  lv_on,  '50% 3-Ph LVRT (t = 5.0–5.3 s)'};
c_off = [0.75 0.15 0.15]; c_on = [0.00 0.45 0.74];

for col = 1:2
    r0 = cases{col,1}; r1 = cases{col,2};
    m0 = (r0.t >= 4.90 & r0.t <= 5.95);
    m1 = (r1.t >= 4.90 & r1.t <= 5.95);

    % Row 1: Peak grid current
    nexttile(tl, col); hold on; grid on; box on;
    patch([5.0 5.3 5.3 5.0],[0 0 110 110],[0.92 0.92 0.92],'EdgeColor','none','FaceAlpha',0.7,'HandleVisibility','off');
    plot(r0.t(m0), r0.Ipk(m0), '--', 'Color', c_off, 'LineWidth', 1.0, 'DisplayName','FRT OFF');
    plot(r1.t(m1), r1.Ipk(m1), '-',  'Color', c_on,  'LineWidth', 1.25,'DisplayName','VI-FRT + DC-Shield');
    yline(2.0*p.Ib_pk, 'k:', '2.0 pu (20.4 A)', 'FontSize', 6.8, 'LabelHorizontalAlignment','right');
    ylim([0, max(26, 1.08*max(r0.Ipk(m0)))]); xlim([4.90 5.95]);
    title(cases{col,3}, 'FontSize', 8.5, 'FontWeight','bold');
    if col == 1, ylabel('I_{pk} (A)', 'FontSize', 8); end
    if col == 1, legend('Location','northeast','FontSize',6.8,'Box','on'); end
    set(gca,'FontSize',7.5,'XTickLabel',[]);

    % Row 2: DC-link voltage
    nexttile(tl, col+2); hold on; grid on; box on;
    patch([5.0 5.3 5.3 5.0],[150 150 900 900],[0.92 0.92 0.92],'EdgeColor','none','FaceAlpha',0.7,'HandleVisibility','off');
    plot(r0.t(m0), r0.Vdc(m0), '--', 'Color', c_off, 'LineWidth', 1.0);
    plot(r1.t(m1), r1.Vdc(m1), '-',  'Color', c_on,  'LineWidth', 1.25);
    yline(1.05*p.Vdc_ref, 'Color',[0.4 0.4 0.4], 'LineStyle','-.', 'LineWidth', 0.8);
    text(5.93, 1.05*p.Vdc_ref + 10, 'Chopper 787.5 V', 'FontSize', 6.4, ...
        'HorizontalAlignment','right', 'VerticalAlignment','bottom', 'Color',[0.3 0.3 0.3]);
    yline(2*p.Vr, 'Color',[0.5 0.3 0.0], 'LineStyle',':', 'LineWidth', 0.8);
    yl_lo = min(620, min(min(r0.Vdc(m0)), min(r1.Vdc(m1))) - 25);
    yl_hi = max(835, max(max(r0.Vdc(m0)), max(r1.Vdc(m1))) + 25);
    ylim([yl_lo, yl_hi]); xlim([4.90 5.95]);
    if col == 1, ylabel('V_{dc} (V)', 'FontSize', 8); end
    set(gca,'FontSize',7.5,'XTickLabel',[]);

    % Row 3: Virtual rotor frequency
    nexttile(tl, col+4); hold on; grid on; box on;
    patch([5.0 5.3 5.3 5.0],[48 48 51 51],[0.92 0.92 0.92],'EdgeColor','none','FaceAlpha',0.7,'HandleVisibility','off');
    plot(r0.t(m0), r0.f(m0), '--', 'Color', c_off, 'LineWidth', 1.0);
    plot(r1.t(m1), r1.f(m1), '-',  'Color', c_on,  'LineWidth', 1.25);
    yline(p.fn, 'k:', 'LineWidth', 0.7);
    yl_flo = min(49.80, min(min(r0.f(m0)), min(r1.f(m1))) - 0.05);
    yl_fhi = max(50.18, max(max(r0.f(m0)), max(r1.f(m1))) + 0.05);
    ylim([yl_flo, yl_fhi]); xlim([4.90 5.95]);
    xlabel('Time (s)', 'FontSize', 8);
    if col == 1, ylabel('f (Hz)', 'FontSize', 8); end
    set(gca,'FontSize',7.5);
end
exportgraphics(fig, [out_stem '.pdf'], 'ContentType','vector');
exportgraphics(fig, [out_stem '.png'], 'Resolution', 300);
end

function export_fig7_disc_passivity(p, out_stem)
fsw = p.fsw; Tsw = 1/fsw; tau_i = 1.0e-3;
f = logspace(1, log10(fsw/2), 6000); w = 2*pi*f; s = 1j*w;
Zs = p.Rs + s*p.Ls; Zg = p.Rg + s*p.Lg; Zc = p.Rc + 1./(s*p.Cf);
z = exp(s*Tsw); a_lpf = Tsw/(2*tau_i);
H_d = (a_lpf*(1 + 1./z)) ./ ((1 + a_lpf) + (a_lpf - 1)./z);
H_c = 1 ./ (1 + s*tau_i);
G_z = (1 - exp(-s*Tsw)) ./ (s*Tsw);

rvec = 0:0.25:45;
fn_list = {
    @(R) R.*H_c,                              'Continuous LPF-VI (0 delay)',      [0.00 0.45 0.74], '-';
    @(R) R.*H_d.*exp(-s*0.5*Tsw).*G_z,        'Discrete 15 kHz Double (1.0 T_{sw})', [0.00 0.62 0.45], '--';
    @(R) R.*H_d.*exp(-s*1.0*Tsw).*G_z,        'Discrete 15 kHz Single (1.5 T_{sw})', [0.85 0.33 0.10], '-';
    @(R) R.*exp(-s*1.0*Tsw).*G_z,             'Discrete 15 kHz Single Raw VI',       [0.40 0.40 0.40], ':';
};

fig = figure('Color','w','Units','inches','Position',[1 1 7.16 2.70]);
tl = tiledlayout(fig, 1, 2, 'TileSpacing','compact', 'Padding','compact');

% Panel (a): min Re{Y_out} vs R_vi
nexttile(tl, 1); hold on; grid on; box on;
patch([0 45 45 0],[-6 -6 0 0],[0.98 0.88 0.88],'EdgeColor','none','HandleVisibility','off');
for m = 1:size(fn_list,1)
    Zfn = fn_list{m,1}; minY = zeros(size(rvec));
    for k = 1:numel(rvec)
        Zout = Zg + Zc.*(Zs + Zfn(rvec(k)))./(Zs + Zc);
        minY(k) = min(real(1./Zout))*1e3;
    end
    plot(rvec, max(minY, -6.0), fn_list{m,4}, 'Color', fn_list{m,3}, 'LineWidth', 1.35, ...
        'DisplayName', fn_list{m,2});
end
yline(0, 'k-', 'LineWidth', 0.8, 'HandleVisibility','off');
xline(6.0, 'Color',[0.2 0.2 0.2], 'LineStyle','-.', 'LineWidth', 0.7, 'HandleVisibility','off');
text(6.6, 0.95, 'R_{vi}=6 \Omega', 'FontSize', 6.5, 'Rotation', 90, 'VerticalAlignment','bottom');
ylim([-6.0 1.4]); xlim([0 45]);
xlabel('Virtual Resistance R_{vi} (\Omega)', 'FontSize', 8);
ylabel('min_\omega Re\{Y_{out}(j\omega)\} (mS)', 'FontSize', 8);
title('(a) Passivity Boundary vs. Delay (f \leq 7.5 kHz)', 'FontSize', 8.3, 'FontWeight','bold');
legend('Location','southwest','FontSize',6.3,'Box','on');
set(gca,'FontSize',7.5);

% Panel (b): Frequency profile at R_vi = 15 Ohm + Weak-Grid SCR=2.5 @ 6 Ohm
nexttile(tl, 2); hold on; grid on; box on;
Zg_w = (p.Zb/2.5)/sqrt(1+4); Lg_w = p.Lg + (Zg_w*2.0)/p.wn; Rg_w = p.Rg + Zg_w;
Zgw = Rg_w + s*Lg_w;
Z_c15 = Zg + Zc.*(Zs + 15*H_c)./(Zs + Zc);
Z_d15 = Zg + Zc.*(Zs + 15*H_d.*exp(-s*0.5*Tsw).*G_z)./(Zs + Zc);
Z_s15 = Zg + Zc.*(Zs + 15*H_d.*exp(-s*1.0*Tsw).*G_z)./(Zs + Zc);
Z_wk6 = Zgw + Zc.*(Zs + 6*H_d.*exp(-s*1.0*Tsw).*G_z)./(Zs + Zc);
semilogx(f, real(Z_c15), '-',  'Color',[0.00 0.45 0.74], 'LineWidth',1.25,'DisplayName','Cont. LPF-VI (15 \Omega, SCR=20)');
semilogx(f, real(Z_d15), '--', 'Color',[0.00 0.62 0.45], 'LineWidth',1.25,'DisplayName','1.0 T_{sw} (15 \Omega, SCR=20)');
semilogx(f, real(Z_s15), '-',  'Color',[0.85 0.33 0.10], 'LineWidth',1.25,'DisplayName','1.5 T_{sw} (15 \Omega, SCR=20)');
semilogx(f, real(Z_wk6), '-.', 'Color',[0.49 0.18 0.56], 'LineWidth',1.20,'DisplayName','1.5 T_{sw} (6 \Omega, SCR=2.5)');
yline(0, 'k-', 'LineWidth', 0.8, 'HandleVisibility','off');
set(gca,'XScale','log','FontSize',7.5);
xlim([10 fsw/2]); ylim([-1.2 12.0]);
xlabel('Frequency (Hz)', 'FontSize', 8);
ylabel('Re\{Z_{out}(j\omega)\} (\Omega)', 'FontSize', 8);
title('(b) Real Output Impedance Profile', 'FontSize', 8.3, 'FontWeight','bold');
legend('Location','northwest','FontSize',6.1,'Box','on');

exportgraphics(fig, [out_stem '.pdf'], 'ContentType','vector');
exportgraphics(fig, [out_stem '.png'], 'Resolution', 300);
end

function export_fig8_scr_cm(T_scr, T_cm, out_stem)
fig = figure('Color','w','Units','inches','Position',[1 1 7.16 2.65]);
tl = tiledlayout(fig, 1, 2, 'TileSpacing','compact', 'Padding','compact');

% Panel (a): SCR sweep
nexttile(tl, 1); hold on; grid on; box on;
vn = T_scr.Properties.VariableNames;
scr = T_scr.(vn{1});
idx_fix = find(contains(vn,'df','IgnoreCase',true) & contains(vn,'fix','IgnoreCase',true),1);
idx_td3 = find(contains(vn,'df','IgnoreCase',true) & contains(vn,'td3','IgnoreCase',true),1);
if ~isempty(idx_fix) && ~isempty(idx_td3)
    semilogx(scr, T_scr.(vn{idx_fix}), 'ko--', 'LineWidth',1.15,'MarkerSize',4.5,'DisplayName','Fixed Nominal');
    semilogx(scr, T_scr.(vn{idx_td3}), 's-',  'Color',[0.00 0.45 0.74],'LineWidth',1.3,'MarkerSize',4.5,'DisplayName','5 kW-Native TD3');
    set(gca,'XScale','log','XTick',scr,'XTickLabel',string(scr),'FontSize',7.5);
    ylim([0 0.22]); xlim([1.3 23]);
    xlabel('Grid Short-Circuit Ratio (SCR)', 'FontSize', 8);
    ylabel('Max |\Deltaf| (Hz)', 'FontSize', 8);
    title('(a) Grid-Strength Sweep (SCR = 1.5–20)', 'FontSize', 8.3, 'FontWeight','bold');
    legend('Location','northeast','FontSize',6.8,'Box','on');
else
    text(0.5,0.5,'Check T\_scr column names','HorizontalAlignment','center');
end

% Panel (b): CM sensitivity log-bar chart
nexttile(tl, 2); hold on; grid on; box on;
vc = T_cm.Properties.VariableNames;
idx_icm = find(contains(vc,'icm','IgnoreCase',true) | contains(vc,'i_cm','IgnoreCase',true),1);
if ~isempty(idx_icm)
    icm = T_cm.(vc{idx_icm});
    short_lbl = {'Ideal','±10% C','15% Unb','1.5µs DT','2.0µs DT','1µF C_{pv}','Worst'};
    if numel(icm) ~= numel(short_lbl), short_lbl = string(1:numel(icm)); end
    barh(icm, 'FaceColor',[0.00 0.45 0.74], 'EdgeColor','none');
    xline(30,  '--', 'Color',[0.85 0.55 0.00], 'LineWidth',1.0);
    xline(300, '-',  'Color',[0.75 0.15 0.15], 'LineWidth',1.2);
    text(28,  0.7, '30 mA',  'FontSize',6.3,'Rotation',90,'HorizontalAlignment','left','Color',[0.65 0.40 0.0]);
    text(275, 0.7, '300 mA', 'FontSize',6.3,'Rotation',90,'HorizontalAlignment','left','Color',[0.70 0.10 0.10]);
    set(gca,'XScale','log','YTick',1:numel(icm),'YTickLabel',short_lbl,'FontSize',7.2);
    xlim([0.04 600]);
    xlabel('i_{cm} RMS (mA, 20–40 ms window)', 'FontSize', 8);
    title('(b) Non-Ideal CM Leakage Corners', 'FontSize', 8.3, 'FontWeight','bold');
else
    text(0.5,0.5,'Check T\_cm column names','HorizontalAlignment','center');
end

exportgraphics(fig, [out_stem '.pdf'], 'ContentType','vector');
exportgraphics(fig, [out_stem '.png'], 'Resolution', 300);
end
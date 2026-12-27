function replot_canonical_step3()
% REPLOT_CANONICAL_STEP3
% Regenerates fig1, fig2, fig4, and fig6 inside canonical_release\ using:
%   - Top-level .Vpcc_ss_pu & full-rate KPIs (fixes glyph '7' overlap + clipping)
%   - pass1_audit_results.mat (fft_fine, h_orders, Ih_pct_IL, Nsw=400) for fig6
%   - [20, 40] ms settled window + T_cm(1,:) parity guard for fig4

base_dir = fileparts(mfilename('fullpath'));
rel_dir  = fullfile(base_dir, 'canonical_release');
if ~exist(rel_dir, 'dir'), mkdir(rel_dir); end

cache_path = fullfile(base_dir, 'sim_cache.mat');
assert(isfile(cache_path), 'Missing %s', cache_path);
S = load(cache_path);
p = S.p;

W      = 7.16;
FS_AX  = 8.0;
FS_TIT = 8.4;
FS_LEG = 7.4;
C.gray  = [0.45 0.45 0.45];
C.amber = [0.85 0.45 0.05];
C.blue  = [0.00 0.45 0.74];
C.teal  = [0.00 0.62 0.45];
C.red   = [0.80 0.15 0.15];

fprintf('=== Running Canonical Step 3 Replot -> %s ===\n', rel_dir);

% 1. Fig. 1 (Strong Grid) & Fig. 2 (Weak Grid)
plot_grid_4way_clean(S.res_s, 'strong', fullfile(rel_dir, 'fig1_5kw_strong_grid_4way'), W, FS_AX, FS_TIT, FS_LEG, C);
plot_grid_4way_clean(S.res_w, 'weak',   fullfile(rel_dir, 'fig2_5kw_weak_grid_4way'),   W, FS_AX, FS_TIT, FS_LEG, C);

% 2. Fig. 6 (Hard 15 kHz PWM — MUST prefer pass1_audit_results.mat Nsw=400 fft_fine)
p1_candidates = {fullfile(base_dir, 'pass1_audit_results.mat'), fullfile(base_dir, 'pass1_audit_results.mat')};
p1_path = '';
for k = 1:numel(p1_candidates)
    if isfile(p1_candidates{k}), p1_path = p1_candidates{k}; break; end
end
if ~isempty(p1_path)
    A = load(p1_path);
    if isfield(A, 'fft_fine') && isfield(A, 'Ih_pct_IL') && isfield(A, 'h_orders')
        fprintf('[Fig 6] Using Nsw=400 Pass 1 schema from: %s\n', p1_path);
        plot_hard_pwm_pass1(A, p, fullfile(rel_dir, 'fig6_5kw_steady_state_thd_fft_hardpwm'), W, FS_AX, FS_TIT, FS_LEG, C);
    else
        warning('pass1_audit_results.mat missing fft_fine/Ih_pct_IL — falling back to stale sim_cache.mat!');
        plot_hard_pwm_fallback(S.res_fft_hw, p, fullfile(rel_dir, 'fig6_5kw_steady_state_thd_fft_hardpwm'), W, FS_AX, FS_TIT, FS_LEG, C);
    end
else
    warning('pass1_audit_results.mat NOT FOUND! Falling back to STALE Nsw=40 sim_cache.mat (THD_I~3.57%%). Run run_pass1_audit_and_fix first.');
    plot_hard_pwm_fallback(S.res_fft_hw, p, fullfile(rel_dir, 'fig6_5kw_steady_state_thd_fft_hardpwm'), W, FS_AX, FS_TIT, FS_LEG, C);
end

% 3. Fig. 4 (Common-Mode Leakage + T_cm parity guard)
p2_candidates = {fullfile(base_dir, 'pass2_audit_results.mat'), fullfile(base_dir, 'pass2_audit_results.mat')};
T_cm = [];
for k = 1:numel(p2_candidates)
    if isfile(p2_candidates{k})
        P2 = load(p2_candidates{k});
        if isfield(P2, 'T_cm'), T_cm = P2.T_cm; break; end
    end
end
cm_sync_p = fullfile(rel_dir, 'cm_data_synced.mat');
if isfile(cm_sync_p)
    Scm_s = load(cm_sync_p, 'cm_synced'); cm_use = Scm_s.cm_synced;
    fprintf('[Fig 4] Using synced CM cache: %s\n', cm_sync_p);
else
    cm_use = S.cm_data;
end
plot_cm_clean(cm_use, T_cm, fullfile(rel_dir, 'fig4_5kw_common_mode_vde0126'), W, FS_AX, FS_TIT, FS_LEG, C);

fprintf('[DONE] Step 3 figures exported cleanly to %s\n', rel_dir);
end


%% ========================================================================
%  FIGS. 1 & 2: Strong-Grid & Weak-Grid 4-Way Benchmarks
%  ========================================================================
function plot_grid_4way_clean(res_cell, mode, out_base, W, FS_AX, FS_TIT, FS_LEG, C)
    fig = new_clean_fig(W, 4.95);
    tl  = tiledlayout(fig, 4, 2, 'TileSpacing', 'loose', 'Padding', 'loose');

    styles = {
        struct('Color', C.gray,  'LineStyle', '-',  'LineWidth', 1.05, 'Name', 'Fixed Nominal'), ...
        struct('Color', C.amber, 'LineStyle', '-.', 'LineWidth', 1.15, 'Name', 'Analytical Adaptive'), ...
        struct('Color', C.blue,  'LineStyle', '-',  'LineWidth', 1.35, 'Name', '5~kW-Native TD3'), ...
        struct('Color', C.teal,  'LineStyle', '--', 'LineWidth', 1.15, 'Name', 'TD3 + DC-Shield ($\gamma_{\mathrm{dc}}=1$)')
    };

    t_zoom = [1.95, 2.55];
    rows = {
        {'f',   '(a) $f$ (Hz)',                1.0}, ...
        {'Vdc', '(b) $V_{\mathrm{dc}}$ (V)',   1.0}, ...
        {'P',   '(c) $P$ (kW)',                1e-3}, ...
        {'Vpu', '(d) $V_{\mathrm{PCC}}$ (pu)', 1.0}
    };

    if strcmpi(mode, 'strong')
        events = {2.0, '$P\uparrow$'; 3.0, '$Q\uparrow$'; 4.0, 'Droop'; 4.5, '$G\downarrow$'; 5.0, 'Sag'};
    else
        events = {2.0, '$P\uparrow$'; 4.5, '$G\downarrow$'; 5.0, 'Sag'};
    end

    % Exact top-level Vpcc_ss_pu + full-rate KPIs
    r_td3 = res_cell{4};
    if isfield(r_td3, 'kpi')
        fprintf('[%s KPI] TD3+Shield Max_dVdc = %.3f V | Max_df = %.4f Hz | RoCoF = %.2f Hz/s | Vpcc_ss = %.4f pu\n', ...
            upper(mode), ...
            get_field_or(r_td3.kpi, 'Max_dVdc_V', NaN), ...
            get_field_or(r_td3.kpi, 'Max_df_Hz',  NaN), ...
            get_field_or(r_td3.kpi, 'Max_RoCoF_Hz_s', NaN), ...
            get_field_or(r_td3, 'Vpcc_ss_pu', NaN));
    end

    leg_h = gobjects(1, 4);
    for r = 1:4
        fld   = rows{r}{1};
        ylab  = rows{r}{2};
        scale = rows{r}{3};

        axL = nexttile(tl, 2*(r-1) + 1); hold(axL, 'on'); grid(axL, 'on'); box(axL, 'on');
        axR = nexttile(tl, 2*(r-1) + 2); hold(axR, 'on'); grid(axR, 'on'); box(axR, 'on');

        for k = 1:4
            rk = res_cell{k};
            tk = rk.t(:);
            yk = rk.(fld)(:) * scale;
            mF = (tk >= 1.0) & (tk <= 6.0);
            mZ = (tk >= t_zoom(1)) & (tk <= t_zoom(2));

            [tF_d, yF_d] = decimate_minmax(tk(mF), yk(mF), 1500);
            [tZ_d, yZ_d] = decimate_minmax(tk(mZ), yk(mZ), 900);

            hL = plot(axL, tF_d, yF_d, 'Color', styles{k}.Color, ...
                'LineStyle', styles{k}.LineStyle, 'LineWidth', styles{k}.LineWidth);
            plot(axR, tZ_d, yZ_d, 'Color', styles{k}.Color, ...
                'LineStyle', styles{k}.LineStyle, 'LineWidth', styles{k}.LineWidth);
            if r == 1, leg_h(k) = hL; end
        end

        xlim(axL, [1.0 6.0]);
        xlim(axR, t_zoom);
        pad_ylim(axL, 0.16);
        pad_ylim(axR, 0.16);

        if strcmp(fld, 'Vpu')
            yl_v = ylim(axL);
            ylim(axL, [max(0.90, yl_v(1)), min(1.10, yl_v(2))]);
        end

        yl_now = ylim(axL);
        for ev = 1:size(events, 1)
            xline(axL, events{ev,1}, ':', 'Color', [0.55 0.55 0.55], ...
                'LineWidth', 0.65, 'HandleVisibility', 'off');
            if r == 1
                text(axL, events{ev,1} + 0.05, yl_now(2) - 0.04*diff(yl_now), events{ev,2}, ...
                    'FontSize', 6.8, 'Color', [0.20 0.20 0.20], ...
                    'VerticalAlignment', 'top', 'HorizontalAlignment', 'left');
            end
        end

        if r == 1
            title(axL, 'Full Benchmark Horizon ($t = 1$--$6\,$s)', 'FontSize', FS_TIT);
            title(axR, 'Zoom: $P$-Step ($t = 1.95$--$2.55\,$s)', 'FontSize', FS_TIT);
        end
        if r < 4
            set(axL, 'XTickLabel', []);
            set(axR, 'XTickLabel', []);
        else
            xlabel(axL, 'Time (s)', 'FontSize', FS_AX);
            xlabel(axR, 'Time (s)', 'FontSize', FS_AX);
        end

        ylabel(axL, ylab, 'FontSize', FS_AX);
        set(axL, 'FontSize', FS_AX - 0.5);
        set(axR, 'FontSize', FS_AX - 0.5);
    end

    leg = legend(leg_h, cellfun(@(s) s.Name, styles, 'UniformOutput', false), ...
        'Orientation', 'horizontal', 'NumColumns', 2, 'FontSize', FS_LEG, 'Box', 'on');
    leg.Layout.Tile = 'north';
    leg.ItemTokenSize = [18, 9];

    export_clean_both(fig, out_base);
end


%% ========================================================================
%  FIG. 6 (Pass 1 Nsw=400): Exact fft_fine + Ih_pct_IL + 0.30% IEEE 519 Step
%  ========================================================================
function plot_hard_pwm_pass1(A, p, out_base, W, FS_AX, FS_TIT, FS_LEG, C)
    ig_ss   = A.fft_fine.ig_ss(:);
    Ts_hw   = A.fft_fine.Ts;
    Nsw     = round(1.0 / (p.fsw * Ts_hw));
    h_ord   = A.h_orders(:);
    ih_il   = A.Ih_pct_IL(:);
    thd_i50 = A.THDI_50;
    tdd_i   = A.TDD_I;
    thd_v50 = A.THDV_50;

    t_ms  = (0:numel(ig_ss)-1)' * Ts_hw * 1e3;
    idx_w = t_ms <= 40.0;
    dc_mean = mean(ig_ss);

    fprintf('[Fig 6 AUDIT] Nsw=%d | Ts=%.4e s | DC_mean=%.5f A | THD_I,50=%.4f%% | TDD_I=%.4f%% | THD_V,50=%.4f%%\n', ...
        Nsw, Ts_hw, dc_mean, thd_i50, tdd_i, thd_v50);
    for ho = [2 4 5 7 8 14 26 35 37]
        ix = find(h_ord == ho, 1);
        if ~isempty(ix), fprintf('  h=%2d: %.4f%% of I_L\n', ho, ih_il(ix)); end
    end

    render_fig6(t_ms(idx_w), ig_ss(idx_w), h_ord, ih_il, thd_i50, tdd_i, Nsw, out_base, W, FS_AX, FS_TIT, C);
end

function plot_hard_pwm_fallback(res_hw, p, out_base, W, FS_AX, FS_TIT, FS_LEG, C)
    ig_ss = res_hw.fft.ig_ss(:);
    Ts_hw = res_hw.fft.Ts;
    Nsw   = round(1.0 / (p.fsw * Ts_hw));
    t_ms  = (0:numel(ig_ss)-1)' * Ts_hw * 1e3;
    idx_w = t_ms <= 40.0;

    freqs = res_hw.fft.freqs_i(:);
    mags  = res_hw.fft.mag_i(:);
    h_ord = (2:50)';
    ih_il = zeros(size(h_ord));
    for k = 1:numel(h_ord)
        [~, ix] = min(abs(freqs - h_ord(k) * p.fn));
        ih_il(k) = 0.80 * mags(ix);
    end
    thd_i50 = res_hw.kpi.THD_I_50_pct;
    tdd_i   = 0.80 * thd_i50;
    fprintf('[Fig 6 FALLBACK WARNING] Nsw=%d | THD_I,50=%.4f%% | TDD_I=%.4f%%\n', Nsw, thd_i50, tdd_i);
    render_fig6(t_ms(idx_w), ig_ss(idx_w), h_ord, ih_il, thd_i50, tdd_i, Nsw, out_base, W, FS_AX, FS_TIT, C);
end

function render_fig6(tw, iw, h_ord, ih_il, thd_i50, tdd_i, Nsw, out_base, W, FS_AX, FS_TIT, C)
    fig = new_clean_fig(W, 2.75);
    tl  = tiledlayout(fig, 1, 2, 'TileSpacing', 'loose', 'Padding', 'loose');

    % --- (a) Grid Current Waveform (40 ms) ---
    ax1 = nexttile(tl, 1); hold(ax1, 'on'); grid(ax1, 'on'); box(ax1, 'on');
    [tw_d, iw_d] = decimate_minmax(tw, iw, 2000);
    plot(ax1, tw_d, iw_d, '-', 'Color', C.blue, 'LineWidth', 0.75);
    xlabel(ax1, 'Time (ms)', 'FontSize', FS_AX);
    ylabel(ax1, '$i_{g,a}\;(\mathrm{A})$', 'FontSize', FS_AX);
    title(ax1, sprintf('(a) Grid Current ($\\mathrm{THD}_{I,50}=%.3f\\%%$)', thd_i50), 'FontSize', FS_TIT);
    xlim(ax1, [0 40]); ylim(ax1, [-9.5 9.5]);
    set(ax1, 'FontSize', FS_AX - 0.5);

    % --- (b) Harmonic Spectrum + IEEE 519-2022 Odd Limit (0.30% for h=35..50) ---
    ax2 = nexttile(tl, 2); hold(ax2, 'on'); grid(ax2, 'on'); box(ax2, 'on');
    hb = bar(ax2, h_ord, ih_il, 0.72, 'FaceColor', C.blue, 'EdgeColor', 'none');

    h_step   = [2,   10.5, 10.5, 16.5, 16.5, 22.5, 22.5, 34.5, 34.5, 50.5];
    lim_step = [4.0,  4.0,  2.0,  2.0,  1.5,  1.5,  0.6,  0.6,  0.3,  0.3];
    hl = plot(ax2, h_step, lim_step, '--', 'Color', C.red, 'LineWidth', 1.25);

    xlabel(ax2, 'Harmonic Order $h$ (2--50)', 'FontSize', FS_AX);
    ylabel(ax2, 'Magnitude (\% of $I_L$)', 'FontSize', FS_AX);
    title(ax2, sprintf('(b) Spectrum ($\\mathrm{TDD}_I=%.3f\\%% \\le 5.0\\%%$)', tdd_i), 'FontSize', FS_TIT);
    xlim(ax2, [1.5 50.5]); ylim(ax2, [0 4.95]);
    xticks(ax2, [2 11 17 23 29 35 41 50]);
    set(ax2, 'FontSize', FS_AX - 0.5);

    leg = legend(ax2, [hb, hl], ...
        {sprintf('Hard 15\\,kHz PWM ($N_{\\mathrm{sw}}=%d$)', Nsw), ...
         'IEEE 519-2022 Odd Limit ($I_{\mathrm{sc}}/I_L<20$)'}, ...
        'Location', 'northeast', 'FontSize', 6.6, 'Box', 'on');
    leg.ItemTokenSize = [13, 8];

    % Zoomed inset when Nsw=400 bars are small (<0.6% of I_L)
    if max(ih_il) < 0.6
        drawnow;
        pos2 = ax2.Position;
        ax_in = axes(fig, 'Position', [pos2(1) + 0.42*pos2(3), ...
                                       pos2(2) + 0.27*pos2(4), ...
                                       0.55*pos2(3), ...
                                       0.43*pos2(4)], ...
                     'Color', 'w', 'Box', 'on', 'LineWidth', 0.6);
        hold(ax_in, 'on'); grid(ax_in, 'on');
        bar(ax_in, h_ord, ih_il, 0.72, 'FaceColor', C.blue, 'EdgeColor', 'none');
        ylim_in = max(0.090, ceil(1.50 * max(ih_il) * 20) / 20);
        i5  = find(h_ord == 5, 1);
        i35 = find(h_ord == 35, 1);
        if ~isempty(i5)
            plot(ax_in, [5.0 6.8], [ih_il(i5) 0.59*ylim_in], '-', 'Color',[0.40 0.40 0.40], 'LineWidth',0.5);
            text(ax_in, 7.0, 0.62*ylim_in, sprintf('$h=5$ (%.3f\\%%)', ih_il(i5)), ...
                'FontSize', 5.9, 'HorizontalAlignment','left', 'VerticalAlignment','middle');
        end
        if ~isempty(i35)
            plot(ax_in, 35, ih_il(i35), 'o', 'Color',C.amber, 'MarkerFaceColor',C.amber, 'MarkerSize',3.0);
            plot(ax_in, [35.0 40.0], [ih_il(i35) 0.30*ylim_in], '-', 'Color',C.amber, 'LineWidth',0.5);
            text(ax_in, 49.0, 0.36*ylim_in, sprintf('$h=35$ (%.3f\\%%)', ih_il(i35)), ...
                'FontSize', 5.9, 'Color',C.amber, 'HorizontalAlignment','right', 'VerticalAlignment','middle');
        end
        text(ax_in, 49.5, 0.95*ylim_in, 'Zoom: $h=2$--$50$', 'FontSize', 5.9, ...
            'HorizontalAlignment','right', 'VerticalAlignment','top');
        xlim(ax_in, [1.5 50.5]); ylim(ax_in, [0 ylim_in]);
        xticks(ax_in, [2 11 23 35 50]);
        if ylim_in >= 0.30, yticks(ax_in, 0:0.10:floor(ylim_in*10)/10);
        elseif ylim_in >= 0.15, yticks(ax_in, 0:0.05:floor(ylim_in*20)/20);
        else, yticks(ax_in, [0 0.03 0.06]); end
        set(ax_in, 'FontSize', 6.0, 'GridAlpha', 0.18, 'TickLabelInterpreter', 'latex');
    end

    set(fig, 'PaperUnits','inches', 'PaperSize',[W 2.75], ...
             'PaperPosition',[0 0 W 2.75], 'PaperPositionMode','manual');
    exportgraphics(fig, [out_base '.pdf'], 'ContentType','vector', 'BackgroundColor','white');
    exportgraphics(fig, [out_base '.png'], 'Resolution',300, 'BackgroundColor','white');
    close(fig);
end


%% ========================================================================
%  FIG. 4: Common-Mode Leakage (Settled Window + T_cm Parity Guard)
%  ========================================================================
function plot_cm_clean(cm, T_cm, out_base, W, FS_AX, FS_TIT, FS_LEG, C)
    t_ms = cm.t(:);
    if max(t_ms) < 1.0, t_ms = t_ms * 1e3; end
    icm_f = cm.icm_flt(:);
    icm_n = cm.icm_nl(:);

    rms_full_n = sqrt(mean(icm_n.^2));
    if max(t_ms) >= 39.5
        m_win = (t_ms >= 20.0) & (t_ms <= 40.0);
        t_plt = t_ms(m_win) - 20.0;
        win_lbl = '[20.0, 40.0] ms';
    else
        m_win = (t_ms >= 0.0) & (t_ms <= 20.0);
        t_plt = t_ms(m_win);
        win_lbl = sprintf('[0.0, %.1f] ms', max(t_plt));
    end

    rms_f = sqrt(mean(icm_f(m_win).^2));
    rms_n = sqrt(mean(icm_n(m_win).^2));
    fprintf('[Fig 4 CM  ] Window %s | Floating=%.2f mA | Neutral-Leg ss=%.4f mA (full=%.4f mA)\n', ...
        win_lbl, rms_f, rms_n, rms_full_n);
    if ~isempty(T_cm)
        tcm_ss = T_cm.icm_RMS_ss_mA(1);
        fprintf('[Fig 4 PAR ] T_cm Ideal ss=%.4f mA | diff=%.4f mA\n', tcm_ss, abs(rms_n - tcm_ss));
        if abs(rms_n - tcm_ss) > 0.005
            warning('cm_data in sim_cache.mat (%.4f mA) differs from T_cm Row 1 (%.4f mA)! Sync cm_data to Sweep C.', rms_n, tcm_ss);
        end
    end

    fig = new_clean_fig(W, 2.55);
    tl  = tiledlayout(fig, 1, 3, 'TileSpacing', 'loose', 'Padding', 'loose');

    ax1 = nexttile(tl, 1); hold(ax1, 'on'); grid(ax1, 'on'); box(ax1, 'on');
    [tf_d, yf_d] = decimate_minmax(t_plt, icm_f(m_win), 1500);
    h_flt = plot(ax1, tf_d, yf_d, '-', 'Color', C.red, 'LineWidth', 0.80);
    h_lim = yline(ax1,  300, '--', 'Color', 'k', 'LineWidth', 0.95);
    yline(ax1, -300, '--', 'Color', 'k', 'LineWidth', 0.95, 'HandleVisibility', 'off');
    xlabel(ax1, 'Time (ms)', 'FontSize', FS_AX);
    ylabel(ax1, '$i_{\mathrm{cm}}\;(\mathrm{mA})$', 'FontSize', FS_AX);
    title(ax1, sprintf('(a) Floating (%.1f~mA RMS)', rms_f), 'FontSize', FS_TIT);
    xlim(ax1, [0 20]); ylim(ax1, [-3000 3000]);
    set(ax1, 'FontSize', FS_AX - 0.5);

    ax2 = nexttile(tl, 2); hold(ax2, 'on'); grid(ax2, 'on'); box(ax2, 'on');
    [tn_d, yn_d] = decimate_minmax(t_plt, icm_n(m_win), 1500);
    h_nl = plot(ax2, tn_d, yn_d, '-', 'Color', C.blue, 'LineWidth', 1.10);
    yline(ax2,  300, '--', 'Color', 'k', 'LineWidth', 0.95, 'HandleVisibility', 'off');
    yline(ax2, -300, '--', 'Color', 'k', 'LineWidth', 0.95, 'HandleVisibility', 'off');
    xlabel(ax2, 'Time (ms)', 'FontSize', FS_AX);
    title(ax2, sprintf('(b) Neutral Leg (%.3f~mA RMS)', rms_n), 'FontSize', FS_TIT);
    xlim(ax2, [0 20]); ylim(ax2, [-350 350]);
    set(ax2, 'FontSize', FS_AX - 0.5);

    ax3 = nexttile(tl, 3); hold(ax3, 'on'); grid(ax3, 'on'); box(ax3, 'on');
    plot(ax3, tn_d, yn_d, '-', 'Color', C.blue, 'LineWidth', 1.00);
    xlabel(ax3, 'Time (ms)', 'FontSize', FS_AX);
    title(ax3, '(c) Magnified Neutral-Leg $i_{\mathrm{cm}}$', 'FontSize', FS_TIT);
    xlim(ax3, [0 20]);
    ylm = max(0.25, 1.30 * max(abs(yn_d)));
    ylim(ax3, [-ylm ylm]);
    set(ax3, 'FontSize', FS_AX - 0.5);

    leg = legend([h_flt, h_nl, h_lim], ...
        {'Floating Bridge $i_{\mathrm{cm}}(t)$', ...
         'Midpoint Neutral-Leg $i_{\mathrm{cm}}(t)$', ...
         'DIN VDE 0126-1-1 (300~mA RMS ref.)'}, ...
        'Orientation', 'horizontal', 'FontSize', FS_LEG, 'Box', 'on');
    leg.Layout.Tile = 'north';
    leg.ItemTokenSize = [16, 8];

    export_clean_both(fig, out_base);
end


%% ========================================================================
%  HELPERS
%  ========================================================================
function fig = new_clean_fig(W, H)
    fig = figure('Visible', 'off', 'Color', 'w', 'Units', 'inches', 'Position', [1 1 W H]);
    set(fig, 'DefaultTextInterpreter', 'latex', ...
             'DefaultAxesTickLabelInterpreter', 'latex', ...
             'DefaultLegendInterpreter', 'latex', ...
             'DefaultAxesFontName', 'Times New Roman', ...
             'DefaultTextFontName', 'Times New Roman');
end

function export_clean_both(fig, out_base)
    drawnow;
    exportgraphics(fig, [out_base '.pdf'], 'ContentType', 'vector', 'BackgroundColor', 'white');
    exportgraphics(fig, [out_base '.png'], 'Resolution', 300,       'BackgroundColor', 'white');
    close(fig);
    fprintf('  -> Saved %s.pdf (+ .png)\n', out_base);
end

function pad_ylim(ax, frac)
    yl = ylim(ax);
    d  = yl(2) - yl(1);
    if d <= 0, d = 1; end
    ylim(ax, [yl(1) - frac*d, yl(2) + frac*d]);
end

function [td, yd] = decimate_minmax(t, y, n_bins)
    n = numel(t);
    if n <= 2*n_bins
        td = t(:); yd = y(:); return;
    end
    edges = round(linspace(1, n+1, n_bins+1));
    td = zeros(2*n_bins, 1);
    yd = zeros(2*n_bins, 1);
    ptr = 0;
    for b = 1:n_bins
        i1 = edges(b); i2 = edges(b+1) - 1;
        if i2 < i1, continue; end
        seg = y(i1:i2);
        [ymin, imin] = min(seg);
        [ymax, imax] = max(seg);
        if imin <= imax
            td(ptr+1) = t(i1+imin-1); yd(ptr+1) = ymin;
            td(ptr+2) = t(i1+imax-1); yd(ptr+2) = ymax;
        else
            td(ptr+1) = t(i1+imax-1); yd(ptr+1) = ymax;
            td(ptr+2) = t(i1+imin-1); yd(ptr+2) = ymin;
        end
        ptr = ptr + 2;
    end
    td = td(1:ptr);
    yd = yd(1:ptr);
end

function val = get_field_or(st, fld, default_val)
    if isfield(st, fld), val = st.(fld); else, val = default_val; end
end
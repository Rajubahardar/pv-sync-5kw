function rebuild_all_8_ieee_figs()
%% REBUILD_ALL_8_IEEE_FIGS  Exact 1:1 IEEE TPEL Vector PDF Suite (All 8 Figures)
%  Uses save_ieee_pdf.m in E:\fyp\optionC_5kw_v6 and exact verified .mat schemas.
%  Output: E:\fyp\optionC_5kw_v6\canonical_release\*.pdf (+ 300-DPI *.png)

    base_dir = fileparts(mfilename('fullpath'));
    out_dir  = fullfile(base_dir, 'canonical_release');
    if ~isfolder(out_dir), mkdir(out_dir); end
    addpath(base_dir);
    assert(~isempty(which('save_ieee_pdf')), ...
        'save_ieee_pdf.m not found in %s', base_dir);

    % Global typography (IEEE 1:1 scale: 7.5-8.5 pt renders at true 7.5-8.5 pt)
    old_ti = get(groot, 'DefaultTextInterpreter');
    old_li = get(groot, 'DefaultLegendInterpreter');
    old_ai = get(groot, 'DefaultAxesTickLabelInterpreter');
    old_tf = get(groot, 'DefaultTextFontName');
    old_af = get(groot, 'DefaultAxesFontName');
    c_guard = onCleanup(@() set(groot, ...
        'DefaultTextInterpreter', old_ti, ...
        'DefaultLegendInterpreter', old_li, ...
        'DefaultAxesTickLabelInterpreter', old_ai, ...
        'DefaultTextFontName', old_tf, ...
        'DefaultAxesFontName', old_af));
    set(groot, ...
        'DefaultTextInterpreter', 'latex', ...
        'DefaultLegendInterpreter', 'latex', ...
        'DefaultAxesTickLabelInterpreter', 'latex', ...
        'DefaultTextFontName', 'Times New Roman', ...
        'DefaultAxesFontName', 'Times New Roman');

    % Shared colorblind-safe IEEE palette + opaque pastel fills (pure vector)
    C.gray    = [0.38 0.38 0.40];
    C.orange  = [0.85 0.37 0.01];
    C.blue    = [0.00 0.45 0.74];
    C.green   = [0.00 0.56 0.35];
    C.red     = [0.80 0.14 0.14];
    C.purple  = [0.49 0.18 0.56];
    C.dark    = [0.15 0.15 0.15];
    C.pink_bg = [0.98 0.90 0.90];
    C.flt_bg  = [0.92 0.94 0.98];

    fprintf('\n=== Loading canonical .mat caches ===\n');
    S   = load(fullfile(base_dir, 'sim_cache.mat'), 'p', 'res_s', 'res_w');
    P1  = load(fullfile(base_dir, 'pass1_audit_results.mat'));
    P2  = load(fullfile(base_dir, 'pass2_audit_results.mat'), 'T_scr', 'T_cm', 'pass2_disc');
    P2B = load(fullfile(base_dir, 'pass2b_results.mat'), 'T_flt_v2', 'res_b');
    SCM = load(fullfile(out_dir,  'cm_data_synced.mat'), 'cm_synced');
    p   = S.p;

    fprintf('\n=== Rebuilding 8 IEEE TPEL 7.16-in Vector Figures ===\n');

    % Fig 1: Strong-Grid 4-Way Benchmark (SCR = 20, X/R = 10)
    build_fig_4way(S.res_s, p, C, ...
        [2.0, 3.0, 4.0, 4.5, 5.0], ...
        {'$P$', '$Q$', 'Droop', '$G\!\downarrow$', 'Sag'}, ...
        fullfile(out_dir, 'fig1_5kw_strong_grid_4way.pdf'), 'STRONG');

    % Fig 2: Weak-Grid 4-Way Benchmark (SCR = 2.5, X/R = 2.0)
    build_fig_4way(S.res_w, p, C, ...
        [2.0, 4.5, 5.0], ...
        {'$P$', '$G\!\downarrow$', 'Sag'}, ...
        fullfile(out_dir, 'fig2_5kw_weak_grid_4way.pdf'), 'WEAK');

    % Fig 3: 50% SLG & 50% 3-Ph LVRT Fault Ride-Through Ablation
    build_fig3_frt(P2B.T_flt_v2, P2B.res_b, p, C, ...
        fullfile(out_dir, 'fig3_5kw_slg_and_lvrt_frt_v7.pdf'));

    % Fig 4: Common-Mode Leakage (Floating vs Neutral-Leg, VDE 0126-1-1)
    build_fig4_cm(SCM.cm_synced, P2.T_cm, C, ...
        fullfile(out_dir, 'fig4_5kw_common_mode_vde0126.pdf'));

    % Fig 5: 2x2 Hurwitz Maps + LCL VI-FRT Pole Sweep + Re{Y_out(jw)}
    build_fig5_hurwitz_passivity(p, C, ...
        fullfile(out_dir, 'fig5_5kw_hurwitz_passivity_maps.pdf'));

    % Fig 6: Hard 15 kHz PWM Steady-State Current & Harmonic Spectrum (1x2 wide)
    build_fig6_hard_pwm(P1, p, C, ...
        fullfile(out_dir, 'fig6_5kw_steady_state_thd_fft_hardpwm.pdf'));

    % Fig 7: Discrete-Time 15 kHz ZOH + Transport-Delay Passivity (1x2 wide)
    build_fig7_disc_passivity(P2.pass2_disc, p, C, ...
        fullfile(out_dir, 'fig7_pass2_discrete_passivity.pdf'));

    % Fig 8: Multi-SCR Sweep & 7 Non-Ideal CM Leakage Corners
    build_fig8_scr_cm(P2.T_scr, P2.T_cm, SCM.cm_synced, C, ...
        fullfile(out_dir, 'fig8_pass2_scr_and_cm_summary.pdf'));

    clear c_guard;
    fprintf('\n[DONE] All 8 vector PDFs (+ 300-DPI PNGs) exported to:\n  %s\n', out_dir);
end

%% ========================================================================
%  FIG 1 & FIG 2: 4x2 GRID BENCHMARK (7.16 x 4.05 in)
%  ========================================================================
function build_fig_4way(res_cell, p, C, ev_t, ev_lbl, out_pdf, tag)
    W = 7.16; H = 4.05;
    fig = figure('Visible', 'off', 'Color', 'w', 'Units', 'inches', ...
                 'Position', [0.5 0.5 W H]);

    leg_names = {'Fixed Nominal', 'Analytical Adaptive', ...
                 '5\,kW-Native TD3', 'TD3 + DC-Shield ($\gamma_{\mathrm{dc}}=1$)'};
    cols   = {C.gray, C.orange, C.blue, C.green};
    styles = {'-', '-.', '-', '--'};
    lws    = [0.95, 1.05, 1.25, 1.15];

    % Manual normalized margins (zero edge clipping)
    xL = 0.088; wC = 0.402; gapX = 0.090; xR = xL + wC + gapX;
    yBot = 0.095; yTop = 0.825; gapY = 0.038;
    hR = (yTop - yBot - 3*gapY) / 4;
    yRows = yTop - (1:4)*hR - (0:3)*gapY;

    ylbls = {'$f$ (Hz)', '$V_{\mathrm{dc}}$ (V)', '$P$ (kW)', '$V_{\mathrm{PCC}}$ (pu)'};
    row_tags = {'(a)', '(b)', '(c)', '(d)'};

    % Precompute arrays and robust y-limits
    nC = numel(res_cell);
    t_all = cell(1, nC); dt_all = zeros(1, nC);
    y_full = cell(4, nC); y_zoom = cell(4, nC); tz_all = cell(1, nC);
    for k = 1:nC
        r = res_cell{k};
        t = r.t(:);
        dt_all(k) = median(diff(t));
        t_all{k} = t;
        P_kw = r.P(:);
        if max(abs(P_kw)) > 100, P_kw = P_kw / 1e3; end
        n_cyc = max(1, round(0.02 / max(dt_all(k), 1e-6)));
        vpu_avg = movmean(r.Vpu(:), n_cyc);

        y_full{1, k} = r.f(:);
        y_full{2, k} = r.Vdc(:);
        y_full{3, k} = P_kw;
        y_full{4, k} = r.Vpu(:);

        mz = (t >= 1.95) & (t <= 2.55);
        tz_all{k} = t(mz);
        y_zoom{1, k} = r.f(mz);
        y_zoom{2, k} = r.Vdc(mz);
        y_zoom{3, k} = P_kw(mz);
        y_zoom{4, k} = vpu_avg(mz); % 20 ms cycle average eliminates 100 Hz ripple block
    end

    % Compute y-limits ignoring t < 1.05 s breaker-closure spike on V_PCC full view
    yl_full = zeros(4, 2); yl_zoom = zeros(4, 2);
    for row = 1:4
        vf = []; vz = [];
        for k = 1:nC
            t = t_all{k};
            if row == 4
                mf = (t >= 1.05) & (t <= 6.0);
            else
                mf = (t >= 1.0) & (t <= 6.0);
            end
            vf = [vf; y_full{row, k}(mf)]; %#ok<AGROW>
            vz = [vz; y_zoom{row, k}];     %#ok<AGROW>
        end
        yl_full(row, :) = pad_bounds(vf, 0.14, row == 1);
        yl_zoom(row, :) = pad_bounds(vz, 0.16, row == 1);
    end
    % Extra headroom on row 1 full for staggered event tags
    d1 = diff(yl_full(1,:));
    yl_full(1, 2) = yl_full(1, 2) + 0.18 * d1;
    % Nice P floor/ceiling
    yl_full(3, 1) = min(yl_full(3, 1), -0.35);
    yl_zoom(3, 1) = min(yl_zoom(3, 1), -0.35);

    ax_leg_h = gobjects(1, nC);
    for row = 1:4
        for col = 1:2
            if col == 1
                pos = [xL, yRows(row), wC, hR];
            else
                pos = [xR, yRows(row), wC, hR];
            end
            ax = axes(fig, 'Position', pos); %#ok<LAXES>
            hold(ax, 'on'); grid(ax, 'on'); box(ax, 'on');

            % Subtle event lines on full horizon
            if col == 1
                for e = 1:numel(ev_t)
                    xline(ax, ev_t(e), '--', 'Color', [0.58 0.58 0.62], ...
                        'LineWidth', 0.55, 'HandleVisibility', 'off');
                end
            else
                xline(ax, 2.0, '--', 'Color', [0.58 0.58 0.62], ...
                    'LineWidth', 0.55, 'HandleVisibility', 'off');
            end

            % Plot 4 controllers
            for k = 1:nC
                if col == 1
                    m_h = (t_all{k} >= 1.0) & (t_all{k} <= 6.0);
                    [td, yd] = decimate_minmax(t_all{k}(m_h), y_full{row, k}(m_h), 550);
                    % Light background ripple for V_PCC full? No, keep cycle avg on zoom only
                else
                    td = tz_all{k}; yd = y_zoom{row, k};
                end
                h = plot(ax, td, yd, styles{k}, 'Color', cols{k}, ...
                    'LineWidth', lws(k), 'DisplayName', leg_names{k});
                if row == 1 && col == 1
                    ax_leg_h(k) = h;
                end
            end

            if col == 1
                xlim(ax, [1.0 6.0]);
                ylim(ax, yl_full(row, :));
                xticks(ax, 1:6);
                ylabel(ax, sprintf('%s %s', row_tags{row}, ylbls{row}), 'FontSize', 8.0);
            else
                xlim(ax, [1.95 2.55]);
                ylim(ax, yl_zoom(row, :));
                xticks(ax, 2.0:0.1:2.5);
                if row == 4
                    text(ax, 0.98, 0.08, '20\,ms cycle avg.', 'Units', 'normalized', ...
                        'FontSize', 6.4, 'Color', [0.25 0.25 0.28], ...
                        'HorizontalAlignment', 'right', 'VerticalAlignment', 'bottom', ...
                        'BackgroundColor', 'w', 'Margin', 0.8);
                end
            end

            % Staggered event labels ONLY inside top-left headroom
            if row == 1 && col == 1
                y_hi = yl_full(1, 2) - 0.03 * diff(yl_full(1,:));
                y_lo = yl_full(1, 2) - 0.16 * diff(yl_full(1,:));
                for e = 1:numel(ev_t)
                    yt = y_hi;
                    if mod(e, 2) == 0, yt = y_lo; end
                    text(ax, ev_t(e), yt, ev_lbl{e}, 'FontSize', 6.5, ...
                        'HorizontalAlignment', 'center', 'VerticalAlignment', 'top', ...
                        'Color', [0.20 0.20 0.22], 'BackgroundColor', 'w', 'Margin', 0.5);
                end
                title(ax, 'Full Benchmark Horizon ($t = 1$--$6$\,s)', ...
                    'FontSize', 8.3, 'FontWeight', 'bold');
            elseif row == 1 && col == 2
                title(ax, 'Zoom: $P$-Step ($t = 1.95$--$2.55$\,s)', ...
                    'FontSize', 8.3, 'FontWeight', 'bold');
            end

            if row < 4
                xticklabels(ax, []);
            else
                xlabel(ax, 'Time (s)', 'FontSize', 8.0);
            end
            style_axes(ax, 7.3);
        end
    end

    % Shared top legend strictly outside axes
    lg = legend(ax_leg_h, leg_names, 'Orientation', 'horizontal', ...
        'FontSize', 7.3, 'Box', 'on', 'EdgeColor', [0.75 0.75 0.78]);
    lg.Units = 'normalized';
    lg.Position = [0.135, 0.922, 0.730, 0.056];

    save_ieee_pdf(fig, out_pdf, W, H);
    close(fig);

    % Verify KPI printout
    r4 = res_cell{4}; m4 = (r4.t >= 1.05 & r4.t <= 6.0);
    fprintf('[FIG %s] TD3+Shield: max|dVdc|=%.3f V | max|df|=%.4f Hz | Vpcc_ss=%.4f pu\n', ...
        tag, max(abs(r4.Vdc(m4) - p.Vdc_ref)), max(abs(r4.f(m4) - p.fn)), r4.Vpcc_ss_pu);
end

%% ========================================================================
%  FIG 3: 50% SLG & 50% 3-PH LVRT ABLATION (7.16 x 3.85 in)
%  ========================================================================
function build_fig3_frt(T_flt, res_b, p, C, out_pdf)
    W = 7.16; H = 3.85;
    fig = figure('Visible', 'off', 'Color', 'w', 'Units', 'inches', ...
                 'Position', [0.5 0.5 W H]);

    sc = string(T_flt.Scenario);
    i_slg_off = find(contains(sc,'50%') & contains(sc,'SLG')  & contains(sc,'OFF'), 1);
    i_slg_on  = find(contains(sc,'50%') & contains(sc,'SLG')  & (contains(sc,'VI-FRT') | contains(sc,'ON')), 1);
    i_lv_off  = find(contains(sc,'50%') & contains(sc,'LVRT') & contains(sc,'OFF'), 1);
    i_lv_on   = find(contains(sc,'50%') & contains(sc,'LVRT') & (contains(sc,'VI-FRT') | contains(sc,'ON')), 1);
    assert(~isempty(i_slg_off) && ~isempty(i_slg_on) && ~isempty(i_lv_off) && ~isempty(i_lv_on), ...
        'Could not locate all 4 50%% SLG/LVRT rows in T_flt_v2.Scenario!');

    fprintf('[FIG 3] Matched rows: SLG[%d,%d] LVRT[%d,%d]\n', ...
        i_slg_off, i_slg_on, i_lv_off, i_lv_on);

    pairs = {res_b{i_slg_off}, res_b{i_slg_on}; ...
             res_b{i_lv_off},  res_b{i_lv_on}};
    col_titles = {'(a) 50\% SLG Fault ($t = 5.0$--$5.3$\,s)', ...
                  '(b) 50\% 3-Ph LVRT ($t = 5.0$--$5.3$\,s)'};

    xL = 0.088; wC = 0.408; gapX = 0.082; xR = xL + wC + gapX;
    yBot = 0.100; yTop = 0.835; gapY = 0.044;
    hR = (yTop - yBot - 2*gapY) / 3;
    yRows = yTop - (1:3)*hR - (0:2)*gapY;

    ylbls = {'$I_{\mathrm{pk}}$ (A)', '$V_{\mathrm{dc}}$ (V)', '$f$ (Hz)'};
    i_lim = 2.0 * p.Ib_pk;
    v_chop = 1.05 * p.Vdc_ref;
    v_2ph  = 2.0  * p.Vr;

    yl_mat = [0, 96;  300, 845; 49.10, 50.60];
    leg_h = gobjects(1, 4);

    for row = 1:3
        for col = 1:2
            if col == 1, pos = [xL, yRows(row), wC, hR];
            else,        pos = [xR, yRows(row), wC, hR]; end
            ax = axes(fig, 'Position', pos); %#ok<LAXES>
            hold(ax, 'on'); grid(ax, 'on'); box(ax, 'on');

            if row == 1 && col == 1
                yl_cur = [0, 72];
            elseif row == 1 && col == 2
                yl_cur = [0, 98];
            elseif row == 2 && col == 1
                yl_cur = [290, 855];
            elseif row == 2 && col == 2
                yl_cur = [500, 855];
            else
                yl_cur = yl_mat(row, :);
            end

            % Opaque pastel fault window
            hp = patch(ax, [5.0 5.3 5.3 5.0], [yl_cur(1) yl_cur(1) yl_cur(2) yl_cur(2)], ...
                C.flt_bg, 'EdgeColor', 'none', 'DisplayName', 'Fault window');
            if row == 1 && col == 1, leg_h(3) = hp; end

            r_off = pairs{col, 1};
            r_on  = pairs{col, 2};
            moff = (r_off.t >= 4.9 & r_off.t <= 5.6);
            mon  = (r_on.t  >= 4.9 & r_on.t  <= 5.6);

            if row == 1
                [to1, yo1] = decimate_minmax(r_off.t(moff), r_off.Ipk(moff), 420);
                [tn1, yn1] = decimate_minmax(r_on.t(mon),   r_on.Ipk(mon),   420);
                h1 = plot(ax, to1, yo1, '-', 'Color', [0.85 0.30 0.25], 'LineWidth', 0.80);
                h2 = plot(ax, tn1, yn1, '-', 'Color', C.blue, 'LineWidth', 1.15);
                hr = yline(ax, i_lim, '--', 'Color', C.dark, 'LineWidth', 0.85);
                if col == 1, leg_h(1) = h1; leg_h(2) = h2; leg_h(4) = hr; end
                text(ax, 5.585, i_lim + 0.04*diff(yl_cur), ...
                    sprintf('$2.0\\,\\mathrm{pu}\\,(%.1f\\,\\mathrm{A})$', i_lim), ...
                    'FontSize', 6.5, 'HorizontalAlignment', 'right', ...
                    'VerticalAlignment', 'bottom', 'Color', C.dark, ...
                    'BackgroundColor', 'w', 'Margin', 1.0);
            elseif row == 2
                [to2, yo2] = decimate_minmax(r_off.t(moff), r_off.Vdc(moff), 420);
                [tn2, yn2] = decimate_minmax(r_on.t(mon),   r_on.Vdc(mon),   420);
                plot(ax, to2, yo2, '-', 'Color', [0.85 0.30 0.25], 'LineWidth', 0.85);
                plot(ax, tn2, yn2, '-', 'Color', C.blue, 'LineWidth', 1.25);
                yline(ax, v_chop, '--', 'Color', C.dark, 'LineWidth', 0.80, 'Layer', 'bottom');
                yline(ax, v_2ph,  ':',  'Color', C.purple, 'LineWidth', 0.90);
                yl_cur = ylim(ax); if yl_cur(2) < v_chop + 0.16*diff(yl_cur), ylim(ax, [yl_cur(1), v_chop + 0.16*diff(yl_cur)]); yl_cur = ylim(ax); end
                text(ax, 5.585, v_chop + 0.045*diff(yl_cur), ...
                    sprintf('Chopper $%.1f\\,\\mathrm{V}$', v_chop), ...
                    'FontSize', 6.4, 'HorizontalAlignment', 'right', ...
                    'VerticalAlignment', 'bottom', 'Color', C.dark, ...
                    'BackgroundColor', 'w', 'Margin', 0.9);
                text(ax, 5.585, v_2ph - 0.04*diff(yl_cur), ...
                    sprintf('$2V_{\\mathrm{ph,pk}}=%.1f\\,\\mathrm{V}$', v_2ph), ...
                    'FontSize', 6.4, 'HorizontalAlignment', 'right', ...
                    'VerticalAlignment', 'top', 'Color', C.purple, ...
                    'BackgroundColor', 'w', 'Margin', 0.9);
            else
                plot(ax, r_off.t(moff), r_off.f(moff), '-', 'Color', [0.85 0.30 0.25], 'LineWidth', 0.90);
                plot(ax, r_on.t(mon),   r_on.f(mon),   '-', 'Color', C.blue, 'LineWidth', 1.25);
                yline(ax, p.fn, ':', 'Color', [0.45 0.45 0.45], 'LineWidth', 0.75);
            end

            xlim(ax, [4.9 5.6]); ylim(ax, yl_cur);
            xticks(ax, 4.9:0.1:5.6);
            if col == 1, ylabel(ax, ylbls{row}, 'FontSize', 8.0); end
            if row == 1, title(ax, col_titles{col}, 'FontSize', 8.3, 'FontWeight', 'bold'); end
            if row < 3
                xticklabels(ax, []);
            else
                xlabel(ax, 'Time (s)', 'FontSize', 8.0);
            end
            set(ax, 'Layer', 'top');
            style_axes(ax, 7.3);
        end
    end

    lg = legend(leg_h, {'FRT OFF', 'VI-FRT + DC-Shield', 'Fault ($5.0$--$5.3$\,s)', 'Limits ($2.0$\,pu / Chopper)'}, ...
        'Orientation', 'horizontal', 'FontSize', 7.3, 'Box', 'on', 'EdgeColor', [0.75 0.75 0.78]);
    lg.Units = 'normalized';
    lg.Position = [0.145, 0.920, 0.710, 0.058];

    save_ieee_pdf(fig, out_pdf, W, H);
    close(fig);
end

%% ========================================================================
%  FIG 4: COMMON-MODE LEAKAGE vs VDE 0126-1-1 (7.16 x 2.45 in)
%  ========================================================================
function build_fig4_cm(cm, T_cm, C, out_pdf)
    W = 7.16; H = 2.45;
    fig = figure('Visible', 'off', 'Color', 'w', 'Units', 'inches', ...
                 'Position', [0.5 0.5 W H]);

    t_ms = cm.t(:);
    if max(t_ms) < 1.0, t_ms = t_ms * 1e3; end
    icm_f = cm.icm_flt(:);
    icm_n = cm.icm_nl(:);

    % Auto-verify units against T_cm.icm_RMS_ss_mA(1)
    if max(t_ms) >= 39.5
        mw = (t_ms >= 20.0) & (t_ms <= 40.0);
        tw = t_ms(mw) - 20.0;
    else
        mw = (t_ms >= 0.0) & (t_ms <= 20.0);
        tw = t_ms(mw);
    end
    tcm_ref = T_cm.icm_RMS_ss_mA(1);
    raw_n_rms = sqrt(mean(icm_n(mw).^2));
    if raw_n_rms < 0.01 * tcm_ref && raw_n_rms > 0
        icm_f = icm_f * 1e3; icm_n = icm_n * 1e3;
    end
    yf = icm_f(mw); yn = icm_n(mw);
    rms_f = sqrt(mean(yf.^2));
    rms_n = sqrt(mean(yn.^2));
    fprintf('[FIG 4 CM] Floating=%.2f mA | Neutral-Leg=%.4f mA (T_cm=%.4f mA)\n', ...
        rms_f, rms_n, tcm_ref);

    [tf_d, yf_d] = decimate_minmax(tw, yf, 420);
    [tn_d, yn_d] = decimate_minmax(tw, yn, 420);

    % Generous gutters so tick labels never collide
    x0 = 0.082; gap = 0.072; wp = (0.980 - x0 - 2*gap) / 3;
    yb = 0.195; hp = 0.605;

    % (a) Floating Bridge
    ax1 = axes(fig, 'Position', [x0, yb, wp, hp]);
    hold(ax1, 'on'); grid(ax1, 'on'); box(ax1, 'on');
    h1 = plot(ax1, tf_d, yf_d, '-', 'Color', C.red, 'LineWidth', 0.45);
    h3 = yline(ax1,  300, '--', 'Color', C.dark, 'LineWidth', 0.80);
         yline(ax1, -300, '--', 'Color', C.dark, 'LineWidth', 0.80);
    xlim(ax1, [0 20]); ylim(ax1, [-3100 3100]);
    xticks(ax1, 0:5:20);
    ylabel(ax1, '$i_{\mathrm{cm}}$ (mA)', 'FontSize', 8.0);
    xlabel(ax1, 'Time (ms)', 'FontSize', 8.0);
    title(ax1, sprintf('(a) Floating ($%.1f\\,\\mathrm{mA}_{\\mathrm{RMS}}$)', rms_f), ...
        'FontSize', 8.1, 'FontWeight', 'bold');
    text(ax1, 0.96, 0.94, 'FAIL VDE', 'Units', 'normalized', 'FontSize', 6.4, ...
        'FontWeight', 'bold', 'Color', C.red, 'HorizontalAlignment', 'right', ...
        'VerticalAlignment', 'top', 'BackgroundColor', 'w', 'EdgeColor', C.red, ...
        'LineWidth', 0.45, 'Margin', 1.2);
    style_axes(ax1, 7.2);

    % (b) Neutral-Leg on VDE +-300 mA Scale
    ax2 = axes(fig, 'Position', [x0 + wp + gap, yb, wp, hp]);
    hold(ax2, 'on'); grid(ax2, 'on'); box(ax2, 'on');
    h2 = plot(ax2, tn_d, yn_d, '-', 'Color', C.blue, 'LineWidth', 1.05);
    yline(ax2,  300, '--', 'Color', C.dark, 'LineWidth', 0.85);
    yline(ax2, -300, '--', 'Color', C.dark, 'LineWidth', 0.85);
    xlim(ax2, [0 20]); ylim(ax2, [-360 360]);
    xticks(ax2, 0:5:20);
    xlabel(ax2, 'Time (ms)', 'FontSize', 8.0);
    title(ax2, sprintf('(b) Neutral-Leg ($%.3f\\,\\mathrm{mA}_{\\mathrm{RMS}}$)', rms_n), ...
        'FontSize', 8.1, 'FontWeight', 'bold');
    text(ax2, 0.96, 0.86, 'PASS VDE', 'Units', 'normalized', 'FontSize', 6.4, ...
        'FontWeight', 'bold', 'Color', C.green, 'HorizontalAlignment', 'right', ...
        'VerticalAlignment', 'top', 'BackgroundColor', 'w', 'EdgeColor', C.green, ...
        'LineWidth', 0.45, 'Margin', 1.2);
    style_axes(ax2, 7.2);

    % (c) Magnified Neutral-Leg
    ax3 = axes(fig, 'Position', [x0 + 2*(wp + gap), yb, wp, hp]);
    hold(ax3, 'on'); grid(ax3, 'on'); box(ax3, 'on');
    plot(ax3, tn_d, yn_d, '-', 'Color', C.blue, 'LineWidth', 0.80);
    ym3 = max(0.35, 1.35 * max(abs(yn)));
    xlim(ax3, [0 20]); ylim(ax3, [-ym3 ym3]);
    xticks(ax3, 0:5:20);
    xlabel(ax3, 'Time (ms)', 'FontSize', 8.0);
    title(ax3, '(c) Magnified Neutral-Leg $i_{\mathrm{cm}}$', ...
        'FontSize', 8.1, 'FontWeight', 'bold');
    text(ax3, 0.96, 0.94, sprintf('Pk: $%.2f\\,\\mathrm{mA}$', max(abs(yn))), ...
        'Units', 'normalized', 'FontSize', 6.4, 'Color', C.blue, ...
        'HorizontalAlignment', 'right', 'VerticalAlignment', 'top', ...
        'BackgroundColor', 'w', 'Margin', 1.0);
    style_axes(ax3, 7.2);

    lg = legend([h1, h2, h3], ...
        {'Floating Bridge $i_{\mathrm{cm}}(t)$', ...
         'Midpoint Neutral-Leg $i_{\mathrm{cm}}(t)$', ...
         'DIN VDE 0126-1-1 ($\pm 300\,\mathrm{mA}_{\mathrm{RMS}}$)'}, ...
        'Orientation', 'horizontal', 'FontSize', 7.3, 'Box', 'on', ...
        'EdgeColor', [0.75 0.75 0.78]);
    lg.Units = 'normalized';
    lg.Position = [0.135, 0.892, 0.730, 0.085];

    save_ieee_pdf(fig, out_pdf, W, H);
    close(fig);
end

%% ========================================================================
%  FIG 5: 2x2 HURWITZ MAPS + LCL VI-FRT POLE SWEEP + Re{Y_out} (7.16 x 4.95 in)
%  ========================================================================
function build_fig5_hurwitz_passivity(p, C, out_pdf)
    W = 7.16; H = 4.95;
    fig = figure('Visible', 'off', 'Color', 'w', 'Units', 'inches', ...
                 'Position', [0.5 0.5 W H]);

    J_vec  = linspace(0.25, 6.0, 25);
    Dp_vec = linspace(0.5,  3.5, 25);
    Z_s = compute_10state_grid(p, J_vec, Dp_vec, 20.0, 10.0, 4000.0, 1500.0);
    Z_w = compute_10state_grid(p, J_vec, Dp_vec,  2.5,  2.0, 4000.0,    0.0);
    w_s = max(Z_s(:)); w_w = max(Z_w(:));

    [rvi, lam_raw, lam_lpf, lam_lpfg] = compute_lcl_vi_sweep(p);
    idx_u = find(lam_raw > 0, 1, 'first');
    rvi_unst = rvi(idx_u);

    % Continuous-time Re{Y_out(jw)} spectrum (10 Hz - 100 kHz)
    f_c = logspace(1, 5, 8000); s = 1j*2*pi*f_c;
    Zs = p.Rs + s*p.Ls; Zg = p.Rg + s*p.Lg; Zc = p.Rc + 1./(s*p.Cf);
    Hc = 1 ./ (1 + s*1.0e-3);
    Y_raw25 = 1 ./ (Zg + Zc.*(Zs + 25.0)./(Zs + Zc));
    Y_lpf25 = 1 ./ (Zg + Zc.*(Zs + 25.0*Hc)./(Zs + Zc));
    Y_lpf45 = 1 ./ (Zg + Zc.*(Zs + 45.0*Hc)./(Zs + Zc));
    [min_y25, i_m25] = min(real(Y_raw25)*1e3);
    f_m25 = f_c(i_m25) / 1e3;

    % Compute exact continuous-time raw-VI passivity loss R_vi threshold
    r_chk = linspace(0, 45, 451);
    rvi_np_cont = NaN;
    for k = 1:numel(r_chk)
        Yk = 1 ./ (Zg + Zc.*(Zs + r_chk(k))./(Zs + Zc));
        if min(real(Yk)) < 0, rvi_np_cont = r_chk(k); break; end
    end
    fprintf(['[FIG 5] Strong worst=%.3f s^-1 | Weak worst=%.3f s^-1 | ', ...
        'Raw VI unstable > %.2f Ohm | Cont. non-passive > %.2f Ohm | ', ...
        'LPF maxRe=%.2f s^-1 | Raw@25 min ReY=%.3f mS @ %.2f kHz\n'], ...
        w_s, w_w, rvi_unst, rvi_np_cont, max(lam_lpf), min_y25, f_m25);

    % 2x2 manual axes coordinates (balanced square-ish contour maps!)
    yTopRow = 0.575; hRow = 0.340;
    yBotRow = 0.105;

    % (a) Strong Grid Contour + fitted colorbar
    ax1 = axes(fig, 'Position', [0.078, yTopRow, 0.340, hRow]);
    hold(ax1, 'on'); box(ax1, 'on');
    contourf(ax1, Dp_vec, J_vec, Z_s, 14, 'LineColor', [0.35 0.35 0.35], 'LineWidth', 0.35);
    [C1, h1c] = contour(ax1, Dp_vec, J_vec, Z_s, [-16, -12, -8, -5, -3], ...
        'LineColor', [0.12 0.12 0.12], 'LineWidth', 0.65);
    clabel(C1, h1c, 'FontSize', 6.4, 'Interpreter', 'latex', 'LabelSpacing', 240);
    plot(ax1, 1.0, 1.0, 'p', 'MarkerSize', 8.5, 'MarkerFaceColor', C.red, ...
        'MarkerEdgeColor', 'w', 'LineWidth', 0.7);
    text(ax1, 1.15, 0.90, 'Nom.', 'FontSize', 6.8, 'Color', C.red, ...
        'BackgroundColor', 'w', 'Margin', 0.8);
    text(ax1, 0.96, 0.95, sprintf('worst: $%.2f\\,\\mathrm{s}^{-1}$', w_s), ...
        'Units', 'normalized', 'FontSize', 6.8, 'HorizontalAlignment', 'right', ...
        'VerticalAlignment', 'top', 'BackgroundColor', 'w', ...
        'EdgeColor', [0.65 0.65 0.68], 'LineWidth', 0.4, 'Margin', 1.3);
    xlim(ax1, [0.5 3.5]); ylim(ax1, [0.25 6.0]);
    xlabel(ax1, '$D_p / D_{p0}$', 'FontSize', 8.0);
    ylabel(ax1, '$J / J_0$', 'FontSize', 8.0);
    title(ax1, '(a) Strong Grid ($\mathrm{SCR}=20$, $\max\mathrm{Re}(\lambda)$)', ...
        'FontSize', 8.2, 'FontWeight', 'bold');
    colormap(ax1, parula(64));
    cb1 = colorbar(ax1); cb1.Position = [0.428, yTopRow, 0.016, hRow];
    cb1.Label.Interpreter = 'latex'; cb1.Label.String = '$\mathrm{s}^{-1}$';
    cb1.FontSize = 6.8;
    style_axes(ax1, 7.3);

    % (b) Weak Grid Contour + fitted colorbar
    ax2 = axes(fig, 'Position', [0.558, yTopRow, 0.340, hRow]);
    hold(ax2, 'on'); box(ax2, 'on');
    contourf(ax2, Dp_vec, J_vec, Z_w, 14, 'LineColor', [0.35 0.35 0.35], 'LineWidth', 0.35);
    [C2, h2c] = contour(ax2, Dp_vec, J_vec, Z_w, [-8, -5, -3, -2, -1.5], ...
        'LineColor', [0.12 0.12 0.12], 'LineWidth', 0.65);
    clabel(C2, h2c, 'FontSize', 6.4, 'Interpreter', 'latex', 'LabelSpacing', 240);
    plot(ax2, 1.0, 1.0, 'p', 'MarkerSize', 8.5, 'MarkerFaceColor', C.red, ...
        'MarkerEdgeColor', 'w', 'LineWidth', 0.7);
    text(ax2, 1.15, 0.90, 'Nom.', 'FontSize', 6.8, 'Color', C.red, ...
        'BackgroundColor', 'w', 'Margin', 0.8);
    text(ax2, 0.96, 0.95, sprintf('worst: $%.2f\\,\\mathrm{s}^{-1}$', w_w), ...
        'Units', 'normalized', 'FontSize', 6.8, 'HorizontalAlignment', 'right', ...
        'VerticalAlignment', 'top', 'BackgroundColor', 'w', ...
        'EdgeColor', [0.65 0.65 0.68], 'LineWidth', 0.4, 'Margin', 1.3);
    xlim(ax2, [0.5 3.5]); ylim(ax2, [0.25 6.0]);
    xlabel(ax2, '$D_p / D_{p0}$', 'FontSize', 8.0);
    ylabel(ax2, '$J / J_0$', 'FontSize', 8.0);
    title(ax2, '(b) Weak Grid ($\mathrm{SCR}=2.5$, $\max\mathrm{Re}(\lambda)$)', ...
        'FontSize', 8.2, 'FontWeight', 'bold');
    colormap(ax2, parula(64));
    cb2 = colorbar(ax2); cb2.Position = [0.908, yTopRow, 0.016, hRow];
    cb2.Label.Interpreter = 'latex'; cb2.Label.String = '$\mathrm{s}^{-1}$';
    cb2.FontSize = 6.8;
    style_axes(ax2, 7.3);

    % (c) LCL + VI-FRT Dominant Pole Sweep
    ax3 = axes(fig, 'Position', [0.078, yBotRow, 0.375, hRow]);
    hold(ax3, 'on'); grid(ax3, 'on'); box(ax3, 'on');
    patch(ax3, [0 45 45 0], [0 0 1150 1150], C.pink_bg, 'EdgeColor', 'none', 'HandleVisibility', 'off');
    plot(ax3, rvi, lam_raw,  '--', 'Color', C.red,   'LineWidth', 1.3, 'DisplayName', 'Raw $-R_{\mathrm{vi}} i_g$');
    plot(ax3, rvi, lam_lpf,  '-',  'Color', C.blue,  'LineWidth', 1.35, 'DisplayName', 'LPF-VI (LCL)');
    plot(ax3, rvi, lam_lpfg, '-.', 'Color', C.green, 'LineWidth', 1.2, 'DisplayName', 'LPF-VI (LCL+SCR20)');
    yline(ax3, 0, 'k-', 'LineWidth', 0.8, 'HandleVisibility', 'off');
    xline(ax3, rvi_unst, ':', 'Color', C.red, 'LineWidth', 0.85, 'HandleVisibility', 'off');
    text(ax3, 2.0, 960, 'Unstable ($\mathrm{Re}>0$)', 'FontSize', 6.7, ...
        'Color', C.red, 'BackgroundColor', C.pink_bg, 'Margin', 0.8);
    text(ax3, rvi_unst - 1.0, 320, sprintf('Raw VI $>%.1f\\,\\Omega$', rvi_unst), ...
        'FontSize', 6.6, 'Color', C.red, 'HorizontalAlignment', 'right', ...
        'BackgroundColor', 'w', 'EdgeColor', [0.85 0.65 0.65], 'LineWidth', 0.35, 'Margin', 1.1);
    xlim(ax3, [0 45]); ylim(ax3, [-1600 1150]);
    xlabel(ax3, 'Virtual Resistance $R_{\mathrm{vi}}$ ($\Omega$)', 'FontSize', 8.0);
    ylabel(ax3, '$\max\mathrm{Re}(\lambda)$ ($\mathrm{s}^{-1}$)', 'FontSize', 8.0);
    title(ax3, '(c) LCL + VI-FRT Pole Sweep ($\tau_i = 1.0$\,ms)', ...
        'FontSize', 8.2, 'FontWeight', 'bold');
    legend(ax3, 'Location', 'southwest', 'FontSize', 6.8, 'Box', 'on', 'EdgeColor', [0.75 0.75 0.78]);
    set(ax3, 'Layer', 'top');
    style_axes(ax3, 7.3);

    % (d) Continuous-Time Output Admittance Conductance Re{Y_out(jw)}
    ax4 = axes(fig, 'Position', [0.558, yBotRow, 0.375, hRow]);
    hold(ax4, 'on'); grid(ax4, 'on'); box(ax4, 'on');
    patch(ax4, [10 1e5 1e5 10], [-6.5 -6.5 0 0], C.pink_bg, 'EdgeColor', 'none', 'HandleVisibility', 'off');
    semilogx(ax4, f_c, real(Y_raw25)*1e3, '--', 'Color', C.red,   'LineWidth', 1.3, ...
        'DisplayName', 'Raw VI ($25\,\Omega$)');
    semilogx(ax4, f_c, real(Y_lpf25)*1e3, '-',  'Color', C.blue,  'LineWidth', 1.35, ...
        'DisplayName', 'LPF-VI ($25\,\Omega$)');
    semilogx(ax4, f_c, real(Y_lpf45)*1e3, '-.', 'Color', C.green, 'LineWidth', 1.2, ...
        'DisplayName', 'LPF-VI ($45\,\Omega$)');
    yline(ax4, 0, 'k-', 'LineWidth', 0.8, 'HandleVisibility', 'off');
    set(ax4, 'XScale', 'log', 'XTick', [10 100 1e3 1e4 1e5], ...
        'XTickLabel', {'$10^1$','$10^2$','$10^3$','$10^4$','$10^5$'});
    xlim(ax4, [10 1e5]); ylim(ax4, [-6.5 14.0]);
    text(ax4, f_m25*1e3 * 1.18, min_y25 + 0.5, ...
        sprintf('$%.2f\\,\\mathrm{mS}$ @ $%.2f\\,\\mathrm{kHz}$', min_y25, f_m25), ...
        'FontSize', 6.5, 'Color', C.red, 'BackgroundColor', 'w', ...
        'EdgeColor', [0.85 0.65 0.65], 'LineWidth', 0.35, 'Margin', 1.0);
    text(ax4, 15, -5.6, 'Non-passive ($\mathrm{Re}<0$)', 'FontSize', 6.5, ...
        'Color', C.red, 'BackgroundColor', C.pink_bg, 'Margin', 0.6);
    xlabel(ax4, 'Frequency $f$ (Hz)', 'FontSize', 8.0);
    ylabel(ax4, '$\mathrm{Re}\{Y_{\mathrm{out}}(j\omega)\}$ (mS)', 'FontSize', 8.0);
    title(ax4, '(d) Output Admittance ($\tau_i = 1.0$\,ms)', ...
        'FontSize', 8.2, 'FontWeight', 'bold');
    legend(ax4, 'Location', 'northeast', 'FontSize', 6.8, 'Box', 'on', 'EdgeColor', [0.75 0.75 0.78]);
    set(ax4, 'Layer', 'top');
    style_axes(ax4, 7.3);

    save_ieee_pdf(fig, out_pdf, W, H);
    close(fig);
end

%% ========================================================================
%  FIG 6: HARD 15 kHz PWM CURRENT & SPECTRUM (7.16 x 2.65 in, figure*)
%  ========================================================================
function build_fig6_hard_pwm(P1, p, C, out_pdf)
    W = 7.16; H = 2.65;
    fig = figure('Visible', 'off', 'Color', 'w', 'Units', 'inches', ...
                 'Position', [0.5 0.5 W H]);

    ig = P1.fft_fine.ig_ss(:);
    Ts = P1.fft_fine.Ts;
    t_ms = (0:numel(ig)-1)' * Ts * 1e3;
    mw = (t_ms <= 40.0);
    [td, yd] = decimate_minmax(t_ms(mw), ig(mw), 600);

    h = P1.h_orders(:);
    mag = P1.Ih_pct_IL(:);
    fprintf('[FIG 6] THD_I,50=%.4f%% | TDD_I=%.4f%% | THD_V,50=%.4f%%\n', ...
        P1.THDI_50, P1.TDD_I, P1.THDV_50);

    % Wide 1x2 layout -> every 8 pt label prints at full 8 pt
    ax1 = axes(fig, 'Position', [0.075, 0.185, 0.395, 0.690]);
    hold(ax1, 'on'); grid(ax1, 'on'); box(ax1, 'on');
    plot(ax1, td, yd, '-', 'Color', C.blue, 'LineWidth', 0.90);
    xlim(ax1, [0 40]); ylim(ax1, [-9.8 9.8]);
    xticks(ax1, 0:10:40);
    xlabel(ax1, 'Time (ms)', 'FontSize', 8.0);
    ylabel(ax1, 'Grid Current $i_{g,a}$ (A)', 'FontSize', 8.0);
    title(ax1, sprintf('(a) Grid Current ($\\mathrm{THD}_{I,50} = %.3f\\%%$)', P1.THDI_50), ...
        'FontSize', 8.3, 'FontWeight', 'bold');
    text(ax1, 0.97, 0.94, sprintf('Hard 15\\,kHz PWM\n$N_{\\mathrm{sw}}=400,\\,T_s=%.1f$\\,ns', Ts*1e9), ...
        'Units', 'normalized', 'FontSize', 6.5, 'HorizontalAlignment', 'right', ...
        'VerticalAlignment', 'top', 'BackgroundColor', 'w', ...
        'EdgeColor', [0.72 0.72 0.75], 'LineWidth', 0.35, 'Margin', 1.2);
    style_axes(ax1, 7.3);

    ax2 = axes(fig, 'Position', [0.562, 0.185, 0.415, 0.690]);
    hold(ax2, 'on'); grid(ax2, 'on'); box(ax2, 'on');
    bar(ax2, h, mag, 0.68, 'FaceColor', C.blue, 'EdgeColor', 'none', ...
        'DisplayName', 'Hard 15\,kHz PWM ($N_{\mathrm{sw}}=400$)');
    stairs(ax2, [2 11 17 23 35 50.8], [4.0 2.0 1.5 0.6 0.3 0.3], '--', ...
        'Color', C.red, 'LineWidth', 1.15, ...
        'DisplayName', 'IEEE 519-2022 odd ($I_{\mathrm{sc}}/I_L<20$)');
    xlim(ax2, [1 51]); ylim(ax2, [0 4.55]);
    xticks(ax2, [2 11 17 23 29 35 41 50]);
    xlabel(ax2, 'Harmonic Order $h$ ($2$--$50$)', 'FontSize', 8.0);
    ylabel(ax2, 'Magnitude (\% of $I_L$)', 'FontSize', 8.0);
    title(ax2, sprintf('(b) Spectrum ($\\mathrm{TDD}_I = %.3f\\%%$ vs. $5.0\\%%$)', P1.TDD_I), ...
        'FontSize', 8.3, 'FontWeight', 'bold');
    legend(ax2, 'Location', 'northeast', 'FontSize', 6.5, 'Box', 'on', ...
        'EdgeColor', [0.75 0.75 0.78]);
    style_axes(ax2, 7.3);

    % Clean zoom inset parked in empty mid-right space above h = 18..50
    axin = axes(fig, 'Position', [0.715, 0.365, 0.245, 0.315]);
    hold(axin, 'on'); grid(axin, 'on'); box(axin, 'on');
    bar(axin, h, mag, 0.68, 'FaceColor', C.blue, 'EdgeColor', 'none');
    stairs(axin, [2 11 17 23 35 50.8], [4.0 2.0 1.5 0.6 0.3 0.3], '--', ...
        'Color', C.red, 'LineWidth', 0.90);
    i2  = find(h == 2, 1); i5 = find(h == 5, 1);
    i35 = find(h == 35, 1); i37 = find(h == 37, 1);
    if ~isempty(i5)
        text(axin, 6.2, mag(i5) + 0.035, sprintf('$h{=}5$: %.3f\\%%', mag(i5)), ...
            'FontSize', 5.8, 'Color', C.dark, 'BackgroundColor', 'w', 'Margin', 0.4);
    end
    if ~isempty(i35)
        text(axin, 34.5, mag(i35) + 0.045, sprintf('$h{=}35$: %.3f\\%%', mag(i35)), ...
            'FontSize', 5.8, 'Color', C.dark, 'HorizontalAlignment', 'center', ...
            'BackgroundColor', 'w', 'Margin', 0.4);
    end
    if ~isempty(i2) && ~isempty(i37)
        text(axin, 49.5, 0.265, sprintf('$h{=}2$: %.3f\\%% (even)\n$h{=}37$: %.3f\\%%', ...
            mag(i2), mag(i37)), 'FontSize', 5.4, 'Color', [0.30 0.30 0.32], ...
            'HorizontalAlignment', 'right', 'VerticalAlignment', 'top', ...
            'BackgroundColor', 'w', 'Margin', 0.4);
    end
    xlim(axin, [1 51]); ylim(axin, [0 0.34]);
    xticks(axin, [2 11 23 35 50]); yticks(axin, [0 0.1 0.2 0.3]);
    title(axin, 'Zoom: $h = 2$--$50$ (\% of $I_L$)', 'FontSize', 6.3);
    style_axes(axin, 6.0);

    save_ieee_pdf(fig, out_pdf, W, H);
    close(fig);
end

%% ========================================================================
%  FIG 7: DISCRETE-TIME 15 kHz PASSIVITY (7.16 x 2.85 in, figure*)
%  ========================================================================
function build_fig7_disc_passivity(pd, p, C, out_pdf)
    W = 7.16; H = 2.85;
    fig = figure('Visible', 'off', 'Color', 'w', 'Units', 'inches', ...
                 'Position', [0.5 0.5 W H]);

    Tsw = 1 / p.fsw;
    f = pd.f(:);
    s = 1j*2*pi*f;
    Zs = p.Rs + s*p.Ls; Zg = p.Rg + s*p.Lg; Zc = p.Rc + 1./(s*p.Cf);
    z = exp(s*Tsw); a = Tsw / (2*1.0e-3);
    H_d = (a*(1 + 1./z)) ./ ((1 + a) + (a - 1)./z);
    H_c = 1 ./ (1 + s*1.0e-3);
    G_z = (1 - exp(-s*Tsw)) ./ (s*Tsw);

    rvec = linspace(0, 45, 451);
    z_fns = {
        @(r) r .* H_c,                       'Cont. (0 delay)',        C.blue,   '-';
        @(r) r .* H_d .* exp(-s*0.5*Tsw).*G_z, 'Double ($1.0\,T_{\mathrm{sw}}$)', C.green, '--';
        @(r) r .* H_d .* exp(-s*1.0*Tsw).*G_z, 'Single ($1.5\,T_{\mathrm{sw}}$)', C.orange, '-';
        @(r) r .* exp(-s*1.0*Tsw).*G_z,      'Raw VI ($1.5\,T_{\mathrm{sw}}$)',  C.red,   ':';
    };

    % Compute exact crossing thresholds
    minY_all = zeros(4, numel(rvec));
    r_cross  = nan(1, 4);
    for m = 1:4
        Zfn = z_fns{m, 1};
        for k = 1:numel(rvec)
            Zout = Zg + Zc.*(Zs + Zfn(rvec(k)))./(Zs + Zc);
            minY_all(m, k) = min(real(1./Zout)) * 1e3;
        end
        ic = find(minY_all(m, :) < 0, 1, 'first');
        if ~isempty(ic), r_cross(m) = rvec(ic); end
    end
    fprintf('[FIG 7] Discrete non-passive thresholds (Ohm): Cont=%.1f | 1.0Tsw=%.1f | 1.5Tsw=%.1f | Raw=%.1f\n', ...
        r_cross(1), r_cross(2), r_cross(3), r_cross(4));

    % Panel (a): Passivity boundary
    ax1 = axes(fig, 'Position', [0.080, 0.255, 0.390, 0.635]);
    hold(ax1, 'on'); grid(ax1, 'on'); box(ax1, 'on');
    patch(ax1, [0 45 45 0], [-6.2 -6.2 0 0], C.pink_bg, 'EdgeColor', 'none', 'HandleVisibility', 'off');
    lh1 = gobjects(1, 4);
    for m = 1:4
        lbl = z_fns{m, 2};
        if isnan(r_cross(m))
            lbl = [lbl ' ($>45\,\Omega$)']; %#ok<AGROW>
        else
            lbl = sprintf('%s ($%.1f\\,\\Omega$)', lbl, r_cross(m));
        end
        lh1(m) = plot(ax1, rvec, max(minY_all(m, :), -6.2), z_fns{m, 4}, ...
            'Color', z_fns{m, 3}, 'LineWidth', 1.30, 'DisplayName', lbl);
    end
    yline(ax1, 0, 'k-', 'LineWidth', 0.80, 'HandleVisibility', 'off');
    xline(ax1, 6.0, '-.', 'Color', [0.25 0.25 0.28], 'LineWidth', 0.75, 'HandleVisibility', 'off');
    text(ax1, 6.8, -1.6, '$R_{\mathrm{vi}}=6\,\Omega$ (op.)', 'FontSize', 6.3, ...
        'Rotation', 90, 'VerticalAlignment', 'top', 'HorizontalAlignment', 'left', ...
        'BackgroundColor', C.pink_bg, 'Margin', 0.5);
    text(ax1, 43.8, -5.65, { ...
        sprintf('Off-scale: $1.5\\,T_{\\mathrm{sw}}=%.1f$\\,mS @ $45\\,\\Omega$', minY_all(3, end)), ...
        sprintf('Raw VI $=%.0f$\\,mS @ $25\\,\\Omega$', minY_all(4, find(rvec>=25, 1)))}, ...
        'FontSize', 5.9, 'HorizontalAlignment', 'right', 'VerticalAlignment', 'bottom', ...
        'Color', [0.35 0.08 0.08], 'BackgroundColor', 'w', ...
        'EdgeColor', [0.80 0.65 0.65], 'LineWidth', 0.35, 'Margin', 1.0);
    xlim(ax1, [0 45]); ylim(ax1, [-6.2 1.5]);
    xlabel(ax1, 'Virtual Resistance $R_{\mathrm{vi}}$ ($\Omega$)', 'FontSize', 8.0);
    ylabel(ax1, '$\min_{\omega}\,\mathrm{Re}\{Y_{\mathrm{out}}(j\omega)\}$ (mS)', 'FontSize', 8.0);
    title(ax1, '(a) Passivity Boundary ($15\,\mathrm{kHz}$, $f \le 7.5\,\mathrm{kHz}$)', ...
        'FontSize', 8.2, 'FontWeight', 'bold');
    set(ax1, 'Layer', 'top');
    style_axes(ax1, 7.2);

    lg1 = legend(ax1, lh1, 'NumColumns', 2, 'FontSize', 6.3, 'Box', 'on', ...
        'EdgeColor', [0.75 0.75 0.78]);
    lg1.Units = 'normalized';
    lg1.Position = [0.065, 0.025, 0.420, 0.115];

    % Panel (b): Spectrum from saved pass2_disc struct (6 Ohm vs 15 Ohm)
    i6  = find(pd.R_list == 6,  1);
    i15 = find(pd.R_list == 15, 1);
    assert(~isempty(i6) && ~isempty(i15), 'R_list missing 6 or 15 Ohm!');

    ax2 = axes(fig, 'Position', [0.575, 0.255, 0.395, 0.635]);
    hold(ax2, 'on'); grid(ax2, 'on'); box(ax2, 'on');
    patch(ax2, [100 7500 7500 100], [-0.8 -0.8 0 0], C.pink_bg, 'EdgeColor', 'none', 'HandleVisibility', 'off');
    lh2 = gobjects(1, 4);
    lh2(1) = semilogx(ax2, f, pd.ReY_cont(i15,:)*1e3, '-',  'Color', C.blue,   'LineWidth', 1.25, 'DisplayName', 'Cont. ($15\,\Omega$)');
    lh2(2) = semilogx(ax2, f, pd.ReY_d10(i15,:)*1e3,  '--', 'Color', C.green,  'LineWidth', 1.25, 'DisplayName', '$1.0\,T_{\mathrm{sw}}$ ($15\,\Omega$)');
    lh2(3) = semilogx(ax2, f, pd.ReY_d15(i15,:)*1e3,  '-',  'Color', C.orange, 'LineWidth', 1.25, 'DisplayName', '$1.5\,T_{\mathrm{sw}}$ ($15\,\Omega$)');
    lh2(4) = semilogx(ax2, f, pd.ReY_d15(i6,:)*1e3,   '-.', 'Color', C.purple, 'LineWidth', 1.20, 'DisplayName', '$1.5\,T_{\mathrm{sw}}$ ($6\,\Omega$)');
    yline(ax2, 0, 'k-', 'LineWidth', 0.80, 'HandleVisibility', 'off');
    set(ax2, 'XScale', 'log', 'XTick', [100 250 500 1e3 2e3 5e3 7.5e3], ...
        'XTickLabel', {'0.1','0.25','0.5','1','2','5','7.5'});
    xlim(ax2, [100 7500]); ylim(ax2, [-0.8 6.2]);
    xlabel(ax2, 'Frequency $f$ (kHz)', 'FontSize', 8.0);
    ylabel(ax2, '$\mathrm{Re}\{Y_{\mathrm{out}}(j\omega)\}$ (mS)', 'FontSize', 8.0);
    title(ax2, '(b) Admittance Spectrum ($6$ vs. $15\,\Omega$)', ...
        'FontSize', 8.2, 'FontWeight', 'bold');
    set(ax2, 'Layer', 'top');
    style_axes(ax2, 7.2);

    lg2 = legend(ax2, lh2, 'NumColumns', 2, 'FontSize', 6.3, 'Box', 'on', ...
        'EdgeColor', [0.75 0.75 0.78]);
    lg2.Units = 'normalized';
    lg2.Position = [0.585, 0.025, 0.375, 0.115];

    save_ieee_pdf(fig, out_pdf, W, H);
    close(fig);
end

%% ========================================================================
%  FIG 8: MULTI-SCR SWEEP & 7 CM LEAKAGE CORNERS (7.16 x 2.75 in)
%  ========================================================================
function build_fig8_scr_cm(T_scr, T_cm, cm_synced, C, out_pdf)
    W = 7.16; H = 2.75;
    fig = figure('Visible', 'off', 'Color', 'w', 'Units', 'inches', ...
                 'Position', [0.5 0.5 W H]);

    % (a) SCR sweep: generous right gutter BEFORE (b)'s left label column
    ax1 = axes(fig, 'Position', [0.078, 0.195, 0.355, 0.680]);
    hold(ax1, 'on'); grid(ax1, 'on'); box(ax1, 'on');
    scr = T_scr.SCR(:);
    semilogx(ax1, scr, T_scr.df_Fixed_Hz, 'o--', 'Color', C.dark, 'LineWidth', 1.15, ...
        'MarkerSize', 4.5, 'MarkerFaceColor', 'w', 'DisplayName', 'Fixed Nominal');
    semilogx(ax1, scr, T_scr.df_TD3_Hz,   's-',  'Color', C.blue, 'LineWidth', 1.30, ...
        'MarkerSize', 4.5, 'MarkerFaceColor', C.blue, 'DisplayName', '5\,kW-Native TD3');
    set(ax1, 'XScale', 'log', 'XTick', scr, ...
        'XTickLabel', arrayfun(@(v) sprintf('%.3g', v), scr, 'UniformOutput', false));
    xlim(ax1, [1.3 23]); ylim(ax1, [0 0.22]);
    xlabel(ax1, 'Grid Short-Circuit Ratio (SCR)', 'FontSize', 8.0);
    ylabel(ax1, 'Max $|\Delta f|$ (Hz)', 'FontSize', 8.0);
    title(ax1, '(a) Grid-Strength Sweep ($\mathrm{SCR} = 1.5$--$20$)', ...
        'FontSize', 8.2, 'FontWeight', 'bold');
    legend(ax1, 'Location', 'northeast', 'FontSize', 6.9, 'Box', 'on', ...
        'EdgeColor', [0.75 0.75 0.78]);
    red_min = min(T_scr.df_Red_pct); red_max = max(T_scr.df_Red_pct);
    text(ax1, 0.04, 0.08, sprintf('$\\Delta f_{\\max}$ cut: $%.1f\\%%$--$%.1f\\%%$', red_min, red_max), ...
        'Units', 'normalized', 'FontSize', 6.4, 'Color', C.blue, ...
        'BackgroundColor', 'w', 'EdgeColor', [0.75 0.82 0.90], 'LineWidth', 0.35, 'Margin', 1.0);
    style_axes(ax1, 7.2);

    % (b) Non-ideal CM corners: FULL 1.25 in gutter for y-labels!
    ax2 = axes(fig, 'Position', [0.608, 0.195, 0.370, 0.680]);
    hold(ax2, 'on'); grid(ax2, 'on'); box(ax2, 'on');

    vals = T_cm.icm_RMS_ss_mA(:);
    raw_lbls = string(T_cm.Case);
    fmt_lbls = arrayfun(@sanitize_cm_label, raw_lbls, 'UniformOutput', false);
    nC = numel(vals);

    % Compute floating RMS from synced cache for reference line
    t_m = cm_synced.t(:); if max(t_m) < 1.0, t_m = t_m*1e3; end
    if max(t_m) >= 39.5, mw = (t_m >= 20 & t_m <= 40); else, mw = (t_m >= 0 & t_m <= 20); end
    if_raw = cm_synced.icm_flt(mw);
    if max(abs(if_raw)) < 50, if_raw = if_raw * 1e3; end
    flt_rms = sqrt(mean(if_raw.^2));

    barh(ax2, 1:nC, vals, 0.62, 'FaceColor', C.blue, 'EdgeColor', 'none', 'BaseValue', 0.01);
    set(ax2, 'XScale', 'log');
    xline(ax2, 300, '--', 'Color', C.red, 'LineWidth', 1.10);
    xline(ax2, flt_rms, ':', 'Color', C.dark, 'LineWidth', 1.00);
    for k = 1:nC
        text(ax2, vals(k) * 1.18, k, sprintf('%.2f', vals(k)), ...
            'FontSize', 6.2, 'VerticalAlignment', 'middle', 'Color', C.dark);
    end
    text(ax2, 260, nC + 0.52, 'VDE 300\,mA', 'FontSize', 5.9, 'Color', C.red, ...
        'HorizontalAlignment', 'right', 'VerticalAlignment', 'bottom', ...
        'BackgroundColor', 'w', 'Margin', 0.4);
    text(ax2, flt_rms, nC + 0.52, sprintf('Float %.0f', flt_rms), 'FontSize', 5.9, ...
        'Color', C.dark, 'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
        'BackgroundColor', 'w', 'Margin', 0.4);

    yticks(ax2, 1:nC);
    yticklabels(ax2, fmt_lbls);
    xlim(ax2, [0.03 5500]);
    ylim(ax2, [0.35, nC + 1.05]);
    xticks(ax2, [0.1 1 10 100 1000]);
    xticklabels(ax2, {'$10^{-1}$', '$10^{0}$', '$10^{1}$', '$10^{2}$', '$10^{3}$'});
    xlabel(ax2, '$i_{\mathrm{cm}}$ RMS (mA, $20$--$40$\,ms window)', 'FontSize', 8.0);
    title(ax2, '(b) Non-Ideal CM Leakage Corners', 'FontSize', 8.2, 'FontWeight', 'bold');
    set(ax2, 'Layer', 'top');
    style_axes(ax2, 7.0);

    save_ieee_pdf(fig, out_pdf, W, H);
    close(fig);
    fprintf('[FIG 8] CM corners: %s\n', strjoin(fmt_lbls, ' | '));
end

%% ========================================================================
%  ANALYTICAL & UTILITY HELPERS
%  ========================================================================
function style_axes(ax, fs)
    set(ax, 'FontName', 'Times New Roman', 'FontSize', fs, ...
        'TickLabelInterpreter', 'latex', 'LineWidth', 0.60, ...
        'GridColor', [0.78 0.78 0.80], 'GridAlpha', 0.55, 'Box', 'on', 'TickDir', 'in');
end

function yl = pad_bounds(v, frac, is_freq)
    lo = min(v); hi = max(v);
    d = max(hi - lo, 1e-4);
    if is_freq && d < 0.02, d = 0.02; end
    yl = [lo - frac*d, hi + frac*d];
end

function s = sanitize_cm_label(raw)
    r = lower(char(strtrim(raw)));
    if contains(r, 'ideal')
        s = 'Ideal (Baseline)';
    elseif contains(r, 'split')
        s = 'Split-Cap ($\pm 10\%$)';
    elseif contains(r, 'unbal')
        s = '$15\%$ Unbal. + $\pm 10\%$ C';
    elseif contains(r, '1.5')
        s = 'DT $1.5\,\mu\mathrm{s} + 5\,\mu\mathrm{H}$';
    elseif contains(r, '2.0')
        s = 'DT $2.0\,\mu\mathrm{s} + 20\,\mu\mathrm{H}$';
    elseif contains(r, 'stray')
        s = '$C_{\mathrm{pv,g}} = 1\,\mu\mathrm{F}$';
    elseif contains(r, 'worst')
        s = 'Worst ($1\,\mu\mathrm{F},\,1\,\Omega$)';
    else
        s = char(strtrim(raw));
        s = strrep(s, '%', '\%');
        s = strrep(s, '+/-', '$\pm$');
        s = strrep(s, 'uH', '$\mu\mathrm{H}$');
        s = strrep(s, 'uF', '$\mu\mathrm{F}$');
        s = strrep(s, 'Ohm', '$\Omega$');
        s = strrep(s, '_', '\_');
    end
end

function [td, yd] = decimate_minmax(t, y, n_bins)
    n = numel(t);
    if n <= 2 * n_bins, td = t; yd = y; return; end
    edges = round(linspace(1, n + 1, n_bins + 1));
    td = zeros(2*n_bins, 1); yd = zeros(2*n_bins, 1);
    io = 0;
    for b = 1:n_bins
        i1 = edges(b); i2 = edges(b+1) - 1;
        if i2 < i1, continue; end
        seg = y(i1:i2);
        [ymin, imn] = min(seg); [ymax, imx] = max(seg);
        if imn <= imx
            io = io+1; td(io) = t(i1+imn-1); yd(io) = ymin;
            io = io+1; td(io) = t(i1+imx-1); yd(io) = ymax;
        else
            io = io+1; td(io) = t(i1+imx-1); yd(io) = ymax;
            io = io+1; td(io) = t(i1+imn-1); yd(io) = ymin;
        end
    end
    td = td(1:io); yd = yd(1:io);
end

function [Rvi_vec, lam_raw, lam_lpf_lcl, lam_lpf_scr20] = compute_lcl_vi_sweep(p)
    Ls = p.Ls; Rs = p.Rs; Lg = p.Lg; Rg = p.Rg; Cf = p.Cf; Rc = p.Rc;
    tau_i = 1.0e-3;
    Zg = p.Zb / 20.0;
    Rline = Zg / sqrt(1 + 10^2);
    Lline = Rline * 10 / p.wn;
    Rvi_vec = linspace(0, 45, 451);
    lam_raw = zeros(size(Rvi_vec)); lam_lpf_lcl = lam_raw; lam_lpf_scr20 = lam_raw;
    for idx = 1:numel(Rvi_vec)
        Rvi = Rvi_vec(idx);
        A_raw = [-(Rs+Rc)/Ls, (Rc-Rvi)/Ls, -1/Ls;
                  Rc/Lg,      -(Rg+Rc)/Lg,  1/Lg;
                  1/Cf,       -1/Cf,        0];
        lam_raw(idx) = max(real(eig(A_raw)));
        A_lcl = [-(Rs+Rc)/Ls, Rc/Ls,       -1/Ls, -Rvi/Ls;
                  Rc/Lg,     -(Rg+Rc)/Lg,   1/Lg,  0;
                  1/Cf,      -1/Cf,         0,     0;
                  0,          1/tau_i,      0,    -1/tau_i];
        lam_lpf_lcl(idx) = max(real(eig(A_lcl)));
        Lg_t = Lg + Lline; Rg_t = Rg + Rline;
        A_g = [-(Rs+Rc)/Ls,  Rc/Ls,         -1/Ls,  -Rvi/Ls;
                Rc/Lg_t,    -(Rg_t+Rc)/Lg_t, 1/Lg_t, 0;
                1/Cf,       -1/Cf,           0,      0;
                0,           1/tau_i,        0,     -1/tau_i];
        lam_lpf_scr20(idx) = max(real(eig(A_g)));
    end
end

function Zmap = compute_10state_grid(p, J_vec, Dp_vec, SCR, XR, P0, Q0)
    wn = p.wn; Vr = p.Vr; Ls = p.Ls; Rs = p.Rs; Cf = p.Cf; Rc = p.Rc;
    J0 = p.J0; Dp0 = p.Dp0; Dq = p.Dq; Kexc = p.K_exc; tau_p = 2e-3;
    Zg = p.Zb / SCR; Rline = Zg / sqrt(1 + XR^2); Lline = Rline * XR / wn;
    Lg_t = p.Lg + Lline; Rg_t = p.Rg + Rline;
    rhs = @(x, J, Dp) dq10_rhs(x, J, Dp, wn, Vr, Ls, Rs, Lg_t, Rg_t, Cf, Rc, Dq, Kexc, tau_p, P0, Q0);
    x0 = [0.05; wn; p.Mfif0; 8.0; 0.0; 8.0; 0.0; Vr; 0.0; Vr];
    x_eq = newton_solve(@(x) rhs(x, J0, Dp0), x0);
    Zmap = zeros(numel(J_vec), numel(Dp_vec));
    eps_fd = 1e-6;
    for i = 1:numel(J_vec)
        for j = 1:numel(Dp_vec)
            J = J0 * J_vec(i); Dp = Dp0 * Dp_vec(j);
            A = zeros(10, 10);
            for k = 1:10
                dx = zeros(10, 1); dx(k) = eps_fd * max(1, abs(x_eq(k)));
                A(:, k) = (rhs(x_eq + dx, J, Dp) - rhs(x_eq - dx, J, Dp)) / (2*dx(k));
            end
            Zmap(i, j) = max(real(eig(A)));
        end
    end
end

function dx = dq10_rhs(x, J, Dp, wn, Vr, Ls, Rs, Lg_t, Rg_t, Cf, Rc, Dq, Kexc, tau_p, P0, Q0)
    del = x(1); w = x(2); mf = x(3);
    isd = x(4); isq = x(5); igd = x(6); igq = x(7);
    vcd = x(8); vcq = x(9); vpccf = x(10);
    ed = w*mf*cos(del); eq = w*mf*sin(del);
    vpd = vcd + Rc*(isd - igd); vpq = vcq + Rc*(isq - igq);
    vpcc = sqrt(vpd^2 + vpq^2);
    Te = 1.5*mf*(isd*cos(del) + isq*sin(del));
    Q  = -1.5*w*mf*(-isd*sin(del) + isq*cos(del));
    dx = zeros(10, 1);
    dx(1)  = w - wn;
    dx(2)  = (P0/wn - Te - Dp*(w - wn)) / J;
    dx(3)  = (Q0 - Q + Dq*(Vr - vpccf)) / Kexc;
    dx(4)  = (ed - vpd - Rs*isd)/Ls + wn*isq;
    dx(5)  = (eq - vpq - Rs*isq)/Ls - wn*isd;
    dx(6)  = (vpd - Vr - Rg_t*igd)/Lg_t + wn*igq;
    dx(7)  = (vpq - Rg_t*igq)/Lg_t - wn*igd;
    dx(8)  = (isd - igd)/Cf + wn*vcq;
    dx(9)  = (isq - igq)/Cf - wn*vcd;
    dx(10) = (vpcc - vpccf)/tau_p;
end

function x = newton_solve(f, x)
    eps_fd = 1e-7;
    for iter = 1:50
        fx = f(x);
        if norm(fx, inf) < 1e-10, break; end
        J = zeros(numel(x));
        for k = 1:numel(x)
            dx = zeros(size(x)); dx(k) = eps_fd * max(1, abs(x(k)));
            J(:, k) = (f(x + dx) - f(x - dx)) / (2*dx(k));
        end
        step = -J \ fx;
        alpha = 1.0;
        while alpha > 1e-4 && norm(f(x + alpha*step), inf) >= norm(fx, inf)
            alpha = 0.5 * alpha;
        end
        x = x + alpha * step;
    end
end
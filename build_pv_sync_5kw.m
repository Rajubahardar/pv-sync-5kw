function mdl_path = build_pv_sync_5kw(mdl_name)
% BUILD_PV_SYNC_5KW  Builds one standalone, unified Simulink model:
%   PV_Sync_5kW_Unified.slx
%
% Consolidates:
%   - 5 kW / 400 V_LL / 750 V_dc / 50 Hz / 15 kHz transformerless PV synchronverter
%   - PLL-less virtual-impedance pre-synchronization (t < 1.0 s)
%   - Single-diode PV + boost converter + PASS2B_COND_INT_AW + braking chopper
%   - Fixed / Analytical / 200 Hz TD3 (8->128->128->2 LN-SiLU) + DC-Shield
%   - Independent Tier-1 LPF-VI (vi_en) & Tier-2 i_s backup clamp (ilim_en)
%   - Audited 20 ms FRT hold (< 8% clear) & 60 ms lockout
%   - Switchable cell-averaged (hard_pwm=0) or 15 kHz switched PWM (hard_pwm=1)
%   - Live co-simulated floating vs. midpoint-clamped neutral-leg CM network
%
% Zero Simscape/powerlib dependency; zero algebraic loops (explicit UnitDelays).
% All parameters embedded in PreLoadFcn using relative paths only.

if nargin < 1 || isempty(mdl_name)
    mdl_name = 'PV_Sync_5kW_Unified';
end

proj_dir = fileparts(mfilename('fullpath'));
if isempty(proj_dir), proj_dir = pwd; end
mdl_path = fullfile(proj_dir, [mdl_name '.slx']);

if bdIsLoaded(mdl_name)
    close_system(mdl_name, 0);
end
if isfile(mdl_path)
    delete(mdl_path);
end

%% 1. Embedded PreLoadFcn (makes .slx 100% standalone)
preload_lines = {
    '% === PV_Sync_5kW_Unified Master Parameters (Embedded in .slx) ==='
    'Pn      = 5000.0;                  % Rated active power (W)'
    'Vn_LL   = 400.0;                   % Nominal line-to-line RMS voltage (V)'
    'fn      = 50.0;                    % Nominal grid frequency (Hz)'
    'wn      = 2*pi*fn;                 % Nominal angular frequency (rad/s)'
    'Vr      = sqrt(2)*Vn_LL/sqrt(3);   % Peak phase voltage (326.599 V)'
    'Vdc_ref = 750.0;                   % Split +-375 V DC bus (V)'
    'fsw     = 15000.0;                 % IGBT PWM carrier frequency (Hz)'
    'Zb      = Vn_LL^2 / Pn;            % 32.0 ohm base impedance'
    'Ib_rms  = Pn / (sqrt(3)*Vn_LL);    % 7.217 A RMS'
    'Ib_pk   = sqrt(2)*Ib_rms;          % 10.206 A peak'
    ''
    '% LCL Filter & Pre-Sync Virtual Impedance'
    'Ls = 3.6e-3; Rs = 0.09;'
    'Lg = 1.8e-3; Rg = 0.06;'
    'Cf = 4.7e-6; Rc = 5.3;'
    'Lv = 10.0*Lg; Rv = 10.0*Rg;'
    ''
    '% Synchronverter Core (tau_vpf = 2 ms unified with 10-state dq model)'
    'Dp0     = Pn / (wn^2 * 0.005);     % 10.1321 N*m*s/rad'
    'tau_f   = 0.020;                   % 20 ms mechanical time constant'
    'J0      = Dp0 * tau_f;             % 0.20264 kg*m^2 (H = 2.0 s)'
    'Dq      = Pn / (0.05 * Vr);        % 306.19 Var/V'
    'tau_v_exc = 0.030;                 % 30 ms exciter design time constant'
    'K_exc   = wn * Dq * tau_v_exc;     % 2885.7'
    'tau_vpf = 0.002;                   % 2 ms PCC voltage filter'
    'tau_i   = 0.001;                   % 1 ms FRT grid-current LPF'
    'Mfif0   = Vr / wn;                 % 1.0396 V*s'
    'w_min   = 2*pi*47.5; w_max = 2*pi*52.5;'
    'Mf_min  = 0.2*Mfif0; Mf_max = 2.5*Mfif0;'
    ''
    '% Single-Diode PV (6 kW MPP @ 1000 W/m^2) + Boost + Split DC-Link'
    'V_oc = 600.0; I_sc = 12.9; V_mpp = 500.0; I_mpp = 12.0;'
    'Vth  = (V_mpp - V_oc) / log((I_sc - I_mpp) / I_sc);'
    'I0   = I_sc / (exp(V_oc / Vth) - 1.0);'
    'P_mpp0 = V_mpp * I_mpp;'
    'C_pv = 470e-6; L_b = 5.0e-3; R_b = 0.15;'
    'C_dc = 1100e-6; C_half = 2200e-6; R_bleed = 10000.0;'
    'Kp_dc = 40.0; Ki_dc = 400.0; Kp_i = 8.0;'
    'R_chop = 2.0; V_chop = 1.05 * Vdc_ref;'
    ''
    '% Default Scenario Config (overridden cleanly by run_pv_sync_5kw_outputs.m)'
    'if ~exist(''Ts_sim'',   ''var''), Ts_sim   = 10e-6; end'
    'if ~exist(''StopT'',    ''var''), StopT    = 6.0;   end'
    'if ~exist(''log_decim'',''var''), log_decim= max(1, round(1e-3 / Ts_sim)); end'
    'if ~exist(''cfg_vec'',  ''var'')'
    '    cfg_vec = [Ts_sim; 3; 0; 0.05; 20.0; 10.0; 1; 1; 0; 1500.0; 0; ...'
    '               0.0; 0.05; 0.0; 500e-9; 5.0; 4000.0; 0; 5.0; 5.3; ...'
    '               6.0; 1.25; 0.30; 30.0; 20e-3; 60e-3; 0.08];'
    'end'
    ''
    '% Relative TD3 Actor Weight Load (graceful fallback if .mat absent)'
    'mdl_file = which(''PV_Sync_5kW_Unified.slx'');'
    'if ~isempty(mdl_file), w_dir = fileparts(mdl_file); else, w_dir = pwd; end'
    'w_file = fullfile(w_dir, ''td3_5kw_native_best_weights.mat'');'
    'if isfile(w_file)'
    '    W_raw = load(w_file);'
    '    W0 = double(W_raw.net_0_weight); b0 = double(W_raw.net_0_bias(:));'
    '    W1 = double(W_raw.net_1_weight(:)); b1 = double(W_raw.net_1_bias(:));'
    '    W3 = double(W_raw.net_3_weight); b3 = double(W_raw.net_3_bias(:));'
    '    W4 = double(W_raw.net_4_weight(:)); b4 = double(W_raw.net_4_bias(:));'
    '    W6 = double(W_raw.net_6_weight); b6 = double(W_raw.net_6_bias(:));'
    '    cfg_vec(18) = 1.0;'
    'else'
    '    W0 = zeros(128,8); b0 = zeros(128,1);'
    '    W1 = ones(128,1);  b1 = zeros(128,1);'
    '    W3 = zeros(128,128); b3 = zeros(128,1);'
    '    W4 = ones(128,1);  b4 = zeros(128,1);'
    '    W6 = zeros(2,128); b6 = zeros(2,1);'
    '    cfg_vec(18) = 0.0;'
    '    warning(''PV_Sync_5kW:NoWeights'', ''td3_5kw_native_best_weights.mat not found in %s. Using zero-output TD3 fallback.'', w_dir);'
    'end'
    };
preload_str = strjoin(preload_lines, newline);

%% 2. Create Top-Level Model & Solver Configuration
new_system(mdl_name);
open_system(mdl_name);
set_param(mdl_name, ...
    'SolverType',        'Fixed-step', ...
    'Solver',            'FixedStepDiscrete', ...
    'FixedStep',         'Ts_sim', ...
    'StopTime',          'StopT', ...
    'SaveOutput',        'on', ...
    'SignalLogging',     'off', ...
    'ReturnWorkspaceOutputs', 'on', ...
    'PreLoadFcn',        preload_str, ...
    'Location',          [40 50 1480 860]);

evalin('base', preload_str);

%% 3. Top-Level Sources & Config Vector
add_block('built-in/Clock', [mdl_name '/Clock_t'], ...
    'Position', [30 115 60 145], 'BackgroundColor', 'white');
add_block('built-in/Constant', [mdl_name '/Cfg_Vec'], ...
    'Value', 'cfg_vec', 'SampleTime', 'Ts_sim', ...
    'Position', [30 175 110 205], 'BackgroundColor', '[0.92 0.92 0.92]');

%% 4. Eight Hierarchical, Color-Coded Functional Subsystems
b1 = add_em_subsys(mdl_name, '1_Grid_and_Test_Events',       [180 95  370 215], '[0.86 0.86 0.88]', code_events(), {});
b2 = add_em_subsys(mdl_name, '2_Adaptive_TD3_Supervisor',    [440 310 640 460], '[0.96 0.82 0.94]', code_td3(), ...
    {'W0','b0','W1','b1','W3','b3','W4','b4','W6','b6'});
b3 = add_em_subsys(mdl_name, '3_FRT_TwoTier_Guard',          [440 500 640 620], '[1.00 0.84 0.78]', code_frt(), {});
b4 = add_em_subsys(mdl_name, '4_Synchronverter_Core',        [720 310 925 495], '[0.80 0.95 0.82]', code_sync(), {});
b5 = add_em_subsys(mdl_name, '5_PWM_and_IGBT_Bridge',        [990 120 1175 260], '[1.00 0.90 0.72]', code_pwm(), {});
b6 = add_em_subsys(mdl_name, '6_PV_Boost_and_DCLink',        [720 535 925 660], '[0.78 0.88 1.00]', code_pv_dc(), {});
b7 = add_em_subsys(mdl_name, '7_LCL_Filter_and_CM_Network',  [1235 120 1455 315], '[0.78 0.96 0.94]', code_lcl_cm(), {});
b8 = [mdl_name '/8_Scopes_and_Loggers'];
add_block('built-in/SubSystem', b8, 'Position', [1010 380 1230 620], 'BackgroundColor', '[0.82 0.95 1.00]');
build_loggers(b8);

%% 5. Explicit Top-Level UnitDelay State Registers (Zero Algebraic Loops)
add_block('built-in/UnitDelay', [mdl_name '/Z_lcl'], ...
    'SampleTime', 'Ts_sim', 'InitialCondition', 'zeros(18,1)', ...
    'Position', [1295 360 1335 390], 'Orientation', 'left', 'BackgroundColor', 'yellow');
add_block('built-in/UnitDelay', [mdl_name '/Z_cm'], ...
    'SampleTime', 'Ts_sim', 'InitialCondition', 'zeros(6,1)', ...
    'Position', [1295 415 1335 445], 'Orientation', 'left', 'BackgroundColor', 'yellow');
add_block('built-in/UnitDelay', [mdl_name '/Z_adp'], ...
    'SampleTime', 'Ts_sim', 'InitialCondition', '[J0; Dp0; 1.0; 1.0; fn]', ...
    'Position', [520 250 560 280], 'Orientation', 'left', 'BackgroundColor', 'yellow');
add_block('built-in/UnitDelay', [mdl_name '/Z_frt'], ...
    'SampleTime', 'Ts_sim', 'InitialCondition', '[0; 0; 0; 1.0; 0; 0; 0; 0]', ...
    'Position', [520 650 560 680], 'Orientation', 'left', 'BackgroundColor', 'yellow');
add_block('built-in/UnitDelay', [mdl_name '/Z_sync'], ...
    'SampleTime', 'Ts_sim', 'InitialCondition', '[-0.12; wn; Mfif0; Vr; 0.0]', ...
    'Position', [800 250 840 280], 'Orientation', 'left', 'BackgroundColor', 'yellow');
add_block('built-in/UnitDelay', [mdl_name '/Z_pv'], ...
    'SampleTime', 'Ts_sim', 'InitialCondition', '[595.0; 0.0; Vdc_ref; 0.0; 0.0; 0.0]', ...
    'Position', [800 690 840 720], 'Orientation', 'left', 'BackgroundColor', 'yellow');

%% 6. Wire Cleanly Using Goto/From Tags for Global Feedback Signals
tags = {'t_s', 'cfg', 'ev', 's_lcl', 's_cm', 's_adp', 's_frt', 's_sync', 's_pv', ...
        'adp_o', 'frt_o', 'sync_o', 'v_inv', 'sw_abc', 'm_abc', 'cm_o'};
make_goto(mdl_name, 'Clock_t', 1, 't_s',    [75 118 115 138]);
make_goto(mdl_name, 'Cfg_Vec', 1, 'cfg',    [125 180 165 200]);

% B1: ev = f(t, cfg)
wire_from(mdl_name, {'t_s','cfg'}, b1, [145 110]);
make_goto(mdl_name, '1_Grid_and_Test_Events', 1, 'ev', [385 145 425 165]);

% B2: [s_adp_next, adp_o] = f(t, ev, s_lcl, s_sync, s_pv, s_adp, cfg)
wire_from(mdl_name, {'t_s','ev','s_lcl','s_sync','s_pv','s_adp','cfg'}, b2, [385 320]);
wire_blk(mdl_name, '2_Adaptive_TD3_Supervisor', 1, 'Z_adp', 1);
make_goto(mdl_name, 'Z_adp', 1, 's_adp', [455 255 500 275]);
make_goto(mdl_name, '2_Adaptive_TD3_Supervisor', 2, 'adp_o', [655 415 700 435]);

% B3: [s_frt_next, frt_o] = f(t, ev, s_lcl, s_frt, cfg)
wire_from(mdl_name, {'t_s','ev','s_lcl','s_frt','cfg'}, b3, [385 510]);
wire_blk(mdl_name, '3_FRT_TwoTier_Guard', 1, 'Z_frt', 1);
make_goto(mdl_name, 'Z_frt', 1, 's_frt', [455 655 500 675]);
make_goto(mdl_name, '3_FRT_TwoTier_Guard', 2, 'frt_o', [655 585 700 605]);

% B4: [s_sync_next, sync_o] = f(ev, s_lcl, s_sync, adp_o, frt_o, cfg)
wire_from(mdl_name, {'ev','s_lcl','s_sync','adp_o','frt_o','cfg'}, b4, [665 320]);
wire_blk(mdl_name, '4_Synchronverter_Core', 1, 'Z_sync', 1);
make_goto(mdl_name, 'Z_sync', 1, 's_sync', [735 255 780 275]);
make_goto(mdl_name, '4_Synchronverter_Core', 2, 'sync_o', [940 440 985 460]);

% B5: [v_inv, sw_abc, m_abc] = f(t, sync_o, s_pv, ev, cfg)
wire_from(mdl_name, {'t_s','sync_o','s_pv','ev','cfg'}, b5, [935 130]);
make_goto(mdl_name, '5_PWM_and_IGBT_Bridge', 1, 'v_inv',  [1188 138 1225 158]);
make_goto(mdl_name, '5_PWM_and_IGBT_Bridge', 2, 'sw_abc', [1188 180 1225 200]);
make_goto(mdl_name, '5_PWM_and_IGBT_Bridge', 3, 'm_abc',  [1188 222 1225 242]);

% B6: [s_pv_next] = f(ev, sync_o, s_pv, cfg)
wire_from(mdl_name, {'ev','sync_o','s_pv','cfg'}, b6, [665 545]);
wire_blk(mdl_name, '6_PV_Boost_and_DCLink', 1, 'Z_pv', 1);
make_goto(mdl_name, 'Z_pv', 1, 's_pv', [735 695 780 715]);

% B7: [s_lcl_next, s_cm_next, cm_o] = f(ev, v_inv, sw_abc, s_pv, s_lcl, s_cm, sync_o, cfg)
wire_from(mdl_name, {'ev','v_inv','sw_abc','s_pv','s_lcl','s_cm','sync_o','cfg'}, b7, [1180 128]);
wire_blk(mdl_name, '7_LCL_Filter_and_CM_Network', 1, 'Z_lcl', 1);
wire_blk(mdl_name, '7_LCL_Filter_and_CM_Network', 2, 'Z_cm',  1);
make_goto(mdl_name, 'Z_lcl', 1, 's_lcl', [1235 365 1280 385]);
make_goto(mdl_name, 'Z_cm',  1, 's_cm',  [1235 420 1280 440]);
make_goto(mdl_name, '7_LCL_Filter_and_CM_Network', 3, 'cm_o', [1468 272 1510 292]);

% B8: Loggers & Scopes
wire_from(mdl_name, {'t_s','ev','s_lcl','s_pv','adp_o','frt_o','sync_o','cm_o','sw_abc','m_abc'}, b8, [950 388]);

% Suppress unused warning cleanly
clear tags;

%% 7. Model Annotation & Save
add_block('built-in/Note', [mdl_name '/Title_Note'], ...
    'Position', [420 25 1120 75], ...
    'Text', ['PV_Sync_5kW_Unified.slx — Standalone 5 kW Transformerless PV Synchronverter' newline ...
             'Independent Tier-1/Tier-2 FRT | 20 ms Hold | 2 ms v_pf | DC-Shield | Hard/Avg PWM | Co-Simulated CM']);

save_system(mdl_name, mdl_path);
fprintf('[BUILT] Standalone Simulink model saved: %s\n', mdl_path);
end

%% =========================================================================
%  HELPER FUNCTIONS (Programmatic Subsystem & Stateflow EMChart Builders)
%% =========================================================================
function blk_path = add_em_subsys(mdl, name, pos, color, script_str, param_names)
blk_path = [mdl '/' name];
add_block('simulink/User-Defined Functions/MATLAB Function', blk_path, ...
    'Position', pos, 'BackgroundColor', color);
rt = sfroot;
em = rt.find('-isa', 'Stateflow.EMChart', 'Path', blk_path);
assert(~isempty(em), 'Failed to locate Stateflow.EMChart for %s', blk_path);
em.Script = script_str;
for k = 1:numel(param_names)
    d = em.find('-isa', 'Stateflow.Data', 'Name', param_names{k});
    if ~isempty(d)
        d.Scope = 'Parameter';
        d.Tunable = true;
    end
end
end

function make_goto(mdl, src_name, out_idx, tag_name, pos)
gname = [mdl '/Goto_' tag_name '_' num2str(randi(1e6))];
add_block('built-in/Goto', gname, 'GotoTag', tag_name, 'TagVisibility', 'local', ...
    'Position', pos, 'ShowName', 'off', 'BackgroundColor', '[0.95 0.95 0.95]');
ph_s = get_param([mdl '/' src_name], 'PortHandles');
ph_g = get_param(gname, 'PortHandles');
add_line(mdl, ph_s.Outport(out_idx), ph_g.Inport(1), 'autorouting', 'on');
end

function wire_blk(mdl, src_name, out_idx, dst_name, in_idx)
ph_s = get_param([mdl '/' src_name], 'PortHandles');
ph_d = get_param([mdl '/' dst_name], 'PortHandles');
add_line(mdl, ph_s.Outport(out_idx), ph_d.Inport(in_idx), 'autorouting', 'on');
end

function wire_from(mdl, tag_list, dst_path, base_xy)
ph_d = get_param(dst_path, 'PortHandles');
assert(numel(ph_d.Inport) == numel(tag_list), ...
    'Port count mismatch on %s: expected %d, got %d', dst_path, numel(tag_list), numel(ph_d.Inport));
dy = 22;
for k = 1:numel(tag_list)
    fname = [mdl '/From_' tag_list{k} '_' num2str(randi(1e7))];
    y = base_xy(2) + (k-1)*dy;
    add_block('built-in/From', fname, 'GotoTag', tag_list{k}, ...
        'Position', [base_xy(1) y base_xy(1)+42 y+14], 'ShowName', 'off');
    ph_f = get_param(fname, 'PortHandles');
    add_line(mdl, ph_f.Outport(1), ph_d.Inport(k), 'autorouting', 'on');
end
end

function build_loggers(sub)
names = {'t_s','ev','s_lcl','s_pv','adp_o','frt_o','sync_o','cm_o','sw_abc','m_abc'};
for k = 1:numel(names)
    add_block('built-in/Inport', [sub '/' names{k}], 'Port', num2str(k), ...
        'Position', [30 25+42*(k-1) 60 40+42*(k-1)]);
    tw = [sub '/Log_' names{k}];
    add_block('built-in/ToWorkspace', tw, ...
        'VariableName', ['log_' names{k}], ...
        'SaveFormat', 'Array', ...
        'MaxDataPoints', 'inf', ...
        'Decimation', 'log_decim', ...
        'SampleTime', '-1', ...
        'Position', [150 22+42*(k-1) 245 43+42*(k-1)]);
    add_line(sub, [names{k} '/1'], ['Log_' names{k} '/1']);
end

% Add 4 readable live Scopes inside Subsystem 8 (frequency, P/Q, V_dc, CM)
add_block('built-in/Selector', [sub '/Sel_f'], 'InputPortWidth', '9', 'Indices', '4', 'Position', [310 20 350 45]);
add_block('built-in/Scope',    [sub '/Scope_Freq_Hz'], 'Position', [400 18 440 48]);
add_line(sub, 'sync_o/1', 'Sel_f/1'); add_line(sub, 'Sel_f/1', 'Scope_Freq_Hz/1');

add_block('built-in/Selector', [sub '/Sel_PQ'], 'InputPortWidth', '9', 'Indices', '[5 6]', 'Position', [310 75 350 100]);
add_block('built-in/Scope',    [sub '/Scope_P_Q'], 'Position', [400 73 440 103]);
add_line(sub, 'sync_o/1', 'Sel_PQ/1'); add_line(sub, 'Sel_PQ/1', 'Scope_P_Q/1');

add_block('built-in/Selector', [sub '/Sel_Vdc'], 'InputPortWidth', '6', 'Indices', '3', 'Position', [310 130 350 155]);
add_block('built-in/Scope',    [sub '/Scope_Vdc_V'], 'Position', [400 128 440 158]);
add_line(sub, 's_pv/1', 'Sel_Vdc/1'); add_line(sub, 'Sel_Vdc/1', 'Scope_Vdc_V/1');

add_block('built-in/Selector', [sub '/Sel_CM'], 'InputPortWidth', '6', 'Indices', '[1 2]', 'Position', [310 185 350 210]);
add_block('built-in/Scope',    [sub '/Scope_iCM_A'], 'Position', [400 183 440 213]);
add_line(sub, 'cm_o/1', 'Sel_CM/1'); add_line(sub, 'Sel_CM/1', 'Scope_iCM_A/1');
end

%% =========================================================================
%  EMBEDDED MATLAB FUNCTION SCRIPTS (100% Coder-Compatible, Zero Strings)
%% =========================================================================
function s = code_events()
s = strjoin({
    'function ev = fcn(t, cfg)'
    '% Outputs ev = [vg(3); vm_g; P_set; Q_set; en_Q; G_irr; conn; sag_pu_max]'
    'fn = 50.0; wn = 2.0*pi*fn; Vr = sqrt(2.0)*400.0/sqrt(3.0);'
    'fault_id = cfg(3); sag_depth = cfg(4); Qstep = cfg(10);'
    'droop_always = cfg(11); Pstep = cfg(17); t_flt_s = cfg(19); t_flt_e = cfg(20);'
    'P_set = Pstep * double(t >= 2.0);'
    'Q_set = Qstep * double(t >= 3.0);'
    'en_Q  = double(droop_always > 0.5 || t >= 4.0);'
    'G_irr = 1000.0 - 200.0 * double(t >= 4.5);'
    'conn  = double(t >= 1.0);'
    'sag = [1.0; 1.0; 1.0];'
    'if t >= t_flt_s && t < t_flt_e'
    '    if fault_id > 0.5 && fault_id < 1.5'
    '        sag(1) = 1.0 - sag_depth;'
    '    elseif fault_id >= 1.5'
    '        sag(1) = 1.0 - sag_depth; sag(2) = 1.0 - sag_depth; sag(3) = 1.0 - sag_depth;'
    '    else'
    '        sag(1) = 0.95; sag(2) = 0.95; sag(3) = 0.95;'
    '    end'
    'end'
    'off = [0.0; -2.0*pi/3.0; 2.0*pi/3.0];'
    'vg_raw = Vr .* sag .* sin(wn*t + off);'
    'vg_avg = (vg_raw(1) + vg_raw(2) + vg_raw(3)) / 3.0;'
    'vg = vg_raw - vg_avg;'
    'vm_g = sqrt((2.0/3.0)*(vg(1)^2 + vg(2)^2 + vg(3)^2));'
    'sag_pu_max = max(0.0, (Vr - vm_g)/Vr);'
    'ev = [vg; vm_g; P_set; Q_set; en_Q; G_irr; conn; sag_pu_max];'
    'end'
    }, newline);
end

function s = code_td3()
s = strjoin({
    'function [s_adp_next, adp_o] = fcn(t, ev, s_lcl, s_sync, s_pv, s_adp, cfg, W0, b0, W1, b1, W3, b3, W4, b4, W6, b6)'
    '% 200 Hz Adaptive Supervisor: 0=Fixed, 1=Analytical, 2=TD3, 3=TD3+DC-Shield'
    'Ts = cfg(1); mode_id = cfg(2);'
    'Pn = 5000.0; fn = 50.0; wn = 2.0*pi*fn; Vr = sqrt(2.0)*400.0/sqrt(3.0); Vdc_ref = 750.0;'
    'Dp0 = Pn / (wn^2 * 0.005); J0 = Dp0 * 0.020; P_mpp0 = 6000.0;'
    'dt_rl = 5e-3; rl_sub = max(1, round(dt_rl / Ts));'
    'P_set = ev(5); G_irr = ev(8); conn = ev(9);'
    'i_s = s_lcl(1:3); i_g = s_lcl(4:6); v_c = s_lcl(7:9);'
    'v_pcc = v_c + 5.3*(i_s - i_g);'
    'vm = sqrt((2.0/3.0)*(v_pcc(1)^2 + v_pcc(2)^2 + v_pcc(3)^2));'
    'if conn < 0.5, vm = ev(4); end'
    'w = s_sync(2); P_lp = s_sync(5); V_dc = s_pv(3);'
    'f_now = w / (2.0*pi);'
    'J_adp = s_adp(1); Dp_adp = s_adp(2);'
    'J_sc_prev = s_adp(3); Dp_sc_prev = s_adp(4); f_prev_rl = s_adp(5);'
    'J_sc_eff = J_sc_prev; Dp_sc = Dp_sc_prev; a1 = 0.0; a2 = 0.0;'
    'if conn >= 0.5'
    '    if mode_id < 0.5'
    '        J_adp = J0; Dp_adp = Dp0; J_sc_eff = 1.0; Dp_sc = 1.0;'
    '        J_sc_prev = 1.0; Dp_sc_prev = 1.0; f_prev_rl = f_now;'
    '    elseif mode_id < 1.5'
    '        df_abs = abs(f_now - fn); dP_pu = abs(P_set - P_lp)/Pn;'
    '        J_tgt  = J0  * (1.0 + min(4.0, 12.0*df_abs + 1.5*dP_pu));'
    '        Dp_tgt = Dp0 * (1.0 + min(2.5,  6.0*df_abs + 1.0*dP_pu));'
    '        J_adp  = J_adp  + (Ts/0.04)*(J_tgt  - J_adp);'
    '        Dp_adp = Dp_adp + (Ts/0.04)*(Dp_tgt - Dp_adp);'
    '        J_sc_eff = J_adp/J0; Dp_sc = Dp_adp/Dp0;'
    '        J_sc_prev = J_sc_eff; Dp_sc_prev = Dp_sc; f_prev_rl = f_now;'
    '    else'
    '        k_idx = round(t / Ts);'
    '        if mod(k_idx, rl_sub) == 0'
    '            dw_pu   = (f_now - fn)/fn;'
    '            rc_pu   = min(2.0, max(-2.0, ((f_now - f_prev_rl)/dt_rl)/10.0));'
    '            dP_pu   = (P_set - P_lp)/Pn;'
    '            dV_pu   = (Vr - vm)/Vr;'
    '            dVdc_pu = (V_dc - Vdc_ref)/Vdc_ref;'
    '            pv_m    = min(1.5, max(-0.5, (P_mpp0*(G_irr/1000.0) - P_lp)/Pn));'
    '            obs = [dw_pu; rc_pu; dP_pu; dV_pu; dVdc_pu; pv_m; (J_sc_prev-1.0)/5.0; (Dp_sc_prev-1.0)/2.5];'
    '            % Layer 1: Linear -> LayerNorm -> SiLU'
    '            z1 = W0*obs + b0;'
    '            m1 = sum(z1)/128.0; v1 = sum((z1-m1).^2)/128.0;'
    '            g1 = ((z1-m1)./sqrt(v1+1e-5)).*W1 + b1;'
    '            h1 = g1 ./ (1.0 + exp(-g1));'
    '            % Layer 2: Linear -> LayerNorm -> SiLU'
    '            z2 = W3*h1 + b3;'
    '            m2 = sum(z2)/128.0; v2 = sum((z2-m2).^2)/128.0;'
    '            g2 = ((z2-m2)./sqrt(v2+1e-5)).*W4 + b4;'
    '            h2 = g2 ./ (1.0 + exp(-g2));'
    '            % Output tanh'
    '            a = tanh(W6*h2 + b6);'
    '            a1 = a(1); a2 = a(2);'
    '            if a1 >= 0.0, J_sc = 1.0 + 5.0*a1; else, J_sc = 1.0 + 0.75*a1; end'
    '            if a2 >= 0.0, Dp_sc = 1.0 + 2.5*a2; else, Dp_sc = 1.0 + 0.50*a2; end'
    '            J_sc_eff = J_sc;'
    '            if mode_id >= 2.5 && J_sc > 1.0'
    '                % DC-Shield: attenuate excess inertia linearly for |dVdc| in [2.5%, 7.5%]'
    '                dv_abs = abs(dVdc_pu);'
    '                if dv_abs > 0.025'
    '                    gamma = max(0.0, 1.0 - (dv_abs - 0.025)/0.05);'
    '                    J_sc_eff = 1.0 + gamma*(J_sc - 1.0);'
    '                end'
    '            end'
    '            J_adp = J_sc_eff * J0; Dp_adp = Dp_sc * Dp0;'
    '            J_sc_prev = J_sc; Dp_sc_prev = Dp_sc; f_prev_rl = f_now;'
    '        end'
    '    end'
    'end'
    's_adp_next = [J_adp; Dp_adp; J_sc_prev; Dp_sc_prev; f_prev_rl];'
    'adp_o = [J_adp; Dp_adp; J_sc_eff; Dp_sc; a1; a2];'
    'end'
    }, newline);
end

function s = code_frt()
s = strjoin({
    'function [s_frt_next, frt_o] = fcn(t, ev, s_lcl, s_frt, cfg)'
    '% Two-Tier FRT Guard (t >= 1.05 s):'
    '%   Audited hold time = 20 ms (< 8% sag clear), lockout = 60 ms.'
    '%   vi_en (cfg(7)) and ilim_en (cfg(8)) are independently controllable.'
    'Ts = cfg(1); vi_en = cfg(7); ilim_en = cfg(8);'
    'Rvi_max = cfg(21); I_base = cfg(22); I_add = cfg(23);'
    't_hold = cfg(25); t_lock_set = cfg(26); sag_clr = cfg(27);'
    'Pn = 5000.0; Vn_LL = 400.0; Vr = sqrt(2.0)*Vn_LL/sqrt(3.0);'
    'Ib_pk = sqrt(2.0)*Pn/(sqrt(3.0)*Vn_LL);'
    'i_s = s_lcl(1:3); i_g = s_lcl(4:6); v_c = s_lcl(7:9);'
    'v_pcc = v_c + 5.3*(i_s - i_g);'
    'vm = sqrt((2.0/3.0)*(v_pcc(1)^2 + v_pcc(2)^2 + v_pcc(3)^2));'
    'if ev(9) < 0.5, vm = ev(4); end'
    'dv_sag = max(0.0, Vr - vm);'
    'i_gf = s_frt(1:3); k_mag = s_frt(4); frt_latched = s_frt(5) > 0.5;'
    't_clr = s_frt(6); t_lock = s_frt(7); Rvi_f = s_frt(8);'
    'i_gf = i_gf + (Ts / 1.0e-3)*(i_g - i_gf);'
    'frt_active = false;'
    'any_frt = (vi_en > 0.5) || (ilim_en > 0.5);'
    'if t >= 1.05 && any_frt'
    '    if ~frt_latched'
    '        if dv_sag > 0.10*Vr || (t_lock <= 0.0 && dv_sag > 0.06*Vr && max(abs(i_gf)) > 1.60*Ib_pk)'
    '            frt_latched = true; t_clr = 0.0;'
    '        else'
    '            t_lock = max(0.0, t_lock - Ts);'
    '        end'
    '    else'
    '        if dv_sag < sag_clr*Vr'
    '            t_clr = t_clr + Ts;'
    '            if t_clr >= t_hold'
    '                frt_latched = false; t_lock = t_lock_set; t_clr = 0.0;'
    '            end'
    '        else'
    '            t_clr = 0.0;'
    '        end'
    '    end'
    '    frt_active = frt_latched;'
    '    if frt_active'
    '        km_tgt = min(1.0, max(0.25, vm / Vr));'
    '        if vi_en > 0.5, Rvi_tgt = Rvi_max; else, Rvi_tgt = 0.0; end'
    '    else'
    '        km_tgt = 1.0; Rvi_tgt = 0.0;'
    '    end'
    '    tau_rv = 0.15e-3;'
    '    if Rvi_tgt < Rvi_f, tau_rv = 25.0e-3; end'
    '    k_mag = k_mag + (Ts / 1.0e-3)*(km_tgt - k_mag);'
    '    Rvi_f = Rvi_f + (Ts / tau_rv)*(Rvi_tgt - Rvi_f);'
    'else'
    '    k_mag = 1.0; Rvi_f = 0.0; frt_latched = false; t_clr = 0.0; t_lock = 0.0;'
    'end'
    'if vi_en > 0.5'
    '    I_lim_frt = (I_base + I_add*(1.0 - min(1.0, Rvi_f / max(Rvi_max, 0.1)))) * Ib_pk;'
    'else'
    '    % Constant 1.55 pu when VI is off so Tier-2 can be isolated cleanly'
    '    if frt_active, I_lim_frt = I_base * Ib_pk; else, I_lim_frt = (I_base + I_add) * Ib_pk; end'
    'end'
    's_frt_next = [i_gf; k_mag; double(frt_latched); t_clr; t_lock; Rvi_f];'
    'frt_o = [double(frt_active); k_mag; Rvi_f; I_lim_frt];'
    'end'
    }, newline);
end

function s = code_sync()
s = strjoin({
    'function [s_sync_next, sync_o] = fcn(ev, s_lcl, s_sync, adp_o, frt_o, cfg)'
    '% Synchronverter Core (tau_vpf = 2 ms) + Independent Tier-1 VI & Tier-2 i_s Clamp'
    'Ts = cfg(1); vi_en = cfg(7); ilim_en = cfg(8); R_bk = cfg(24);'
    'Pn = 5000.0; fn = 50.0; wn = 2.0*pi*fn; Vr = sqrt(2.0)*400.0/sqrt(3.0);'
    'Dq = Pn / (0.05*Vr); K_exc = wn*Dq*0.030; Mfif0 = Vr/wn;'
    'w_min = 2.0*pi*47.5; w_max = 2.0*pi*52.5; Mf_min = 0.2*Mfif0; Mf_max = 2.5*Mfif0;'
    'vg = ev(1:3); vm_g = ev(4); P_set = ev(5); Q_set = ev(6); en_Q = ev(7); conn = ev(9);'
    'i_s = s_lcl(1:3); i_g = s_lcl(4:6); v_c = s_lcl(7:9); i_v = s_lcl(16:18);'
    'theta = s_sync(1); w = s_sync(2); Mfif = s_sync(3); v_pcc_f = s_sync(4); P_lp = s_sync(5);'
    'J_adp = adp_o(1); Dp_adp = adp_o(2);'
    'frt_active = frt_o(1) > 0.5; k_mag = frt_o(2); Rvi_f = frt_o(3); I_lim_frt = frt_o(4);'
    'off = [0.0; -2.0*pi/3.0; 2.0*pi/3.0];'
    's_th = sin(theta + off); c_th = cos(theta + off);'
    'e_base = w * Mfif * s_th;'
    'if conn < 0.5'
    '    i_ctrl = i_v; vm = vm_g; v_pcc_dm = vg;'
    '    Te = Mfif*(i_ctrl(1)*s_th(1) + i_ctrl(2)*s_th(2) + i_ctrl(3)*s_th(3));'
    '    Q_inst = -w*Mfif*(i_ctrl(1)*c_th(1) + i_ctrl(2)*c_th(2) + i_ctrl(3)*c_th(3));'
    '    P_inst = w * Te;'
    '    Q_err = -Q_inst + Dq*(vm_g - w*Mfif);'
    '    e_ref = e_base;'
    'else'
    '    v_pcc_raw = v_c + 5.3*(i_s - i_g);'
    '    v_pcc_dm  = v_pcc_raw - (v_pcc_raw(1)+v_pcc_raw(2)+v_pcc_raw(3))/3.0;'
    '    vm = sqrt((2.0/3.0)*(v_pcc_dm(1)^2 + v_pcc_dm(2)^2 + v_pcc_dm(3)^2));'
    '    Te = Mfif*(i_s(1)*s_th(1) + i_s(2)*s_th(2) + i_s(3)*s_th(3));'
    '    P_inst = w * Te;'
    '    Q_inst = -w*Mfif*(i_s(1)*c_th(1) + i_s(2)*c_th(2) + i_s(3)*c_th(3));'
    '    Q_err = (Q_set - Q_inst) + en_Q*Dq*(Vr - v_pcc_f);'
    '    e_ref = e_base;'
    '    % Tier-1: LPF virtual impedance (independently gated by vi_en)'
    '    if vi_en > 0.5'
    '        e_ref = k_mag*e_ref - Rvi_f*i_g;'
    '    end'
    '    % Tier-2: Backup inverter-side (i_s) current limiter (independently gated by ilim_en)'
    '    if ilim_en > 0.5'
    '        for ph = 1:3'
    '            if abs(i_s(ph)) > I_lim_frt'
    '                sgn_i = 1.0; if i_s(ph) < 0.0, sgn_i = -1.0; end'
    '                e_ref(ph) = v_pcc_dm(ph) - R_bk*(i_s(ph) - sgn_i*I_lim_frt);'
    '            end'
    '        end'
    '    end'
    'end'
    '% 2 ms voltage measurement filter (matches dq10 model)'
    'v_pcc_f = v_pcc_f + (Ts / 0.002)*(vm - v_pcc_f);'
    '% Matched mechanical/electrical power scaling during active FRT'
    'P_eff = P_set;'
    'if conn >= 0.5 && frt_active && vi_en > 0.5'
    '    P_eff = P_set * k_mag;'
    'end'
    'dw = ((P_eff/wn) - Te - Dp_adp*(w - wn)) / max(J_adp, 1e-4);'
    'w = min(w_max, max(w_min, w + Ts*dw));'
    'theta = theta + Ts*w;'
    'if ~frt_active'
    '    Mfif = min(Mf_max, max(Mf_min, Mfif + Ts*(Q_err / K_exc)));'
    'end'
    'P_lp = P_lp + (Ts / 0.010)*(P_inst - P_lp);'
    's_sync_next = [theta; w; Mfif; v_pcc_f; P_lp];'
    'sync_o = [e_ref; w/(2.0*pi); P_inst; Q_inst; vm; Te; P_lp];'
    'end'
    }, newline);
end

function s = code_pwm()
s = strjoin({
    'function [v_inv, sw_abc, m_abc] = fcn(t, sync_o, s_pv, ev, cfg)'
    '% Live 0.5*Vdc Normalized SPWM (hard_pwm=0 averaged | hard_pwm=1 15 kHz switched)'
    'fsw = 15000.0; hard_pwm = cfg(9);'
    'e_ref = sync_o(1:3); V_dc = s_pv(3); conn = ev(9);'
    'v_half = max(0.5*V_dc, 50.0);'
    'm_abc = min(1.0, max(-1.0, e_ref ./ v_half));'
    'u_car = mod(t*fsw, 1.0);'
    'if u_car < 0.5, tri = 4.0*u_car - 1.0; else, tri = 3.0 - 4.0*u_car; end'
    'sw_abc = double(m_abc >= tri);'
    'if conn < 0.5'
    '    v_inv = e_ref; sw_abc = [0.0; 0.0; 0.0];'
    'elseif hard_pwm > 0.5'
    '    v_sw = V_dc .* (sw_abc - 0.5);'
    '    v_inv = v_sw - (v_sw(1)+v_sw(2)+v_sw(3))/3.0;'
    'else'
    '    v_av = v_half .* m_abc;'
    '    v_inv = v_av - (v_av(1)+v_av(2)+v_av(3))/3.0;'
    'end'
    'end'
    }, newline);
end

function s = code_pv_dc()
s = strjoin({
    'function s_pv_next = fcn(ev, sync_o, s_pv, cfg)'
    '% Single-Diode PV (6 kW MPP) + Boost + PASS2B_COND_INT_AW + Braking Chopper'
    'Ts = cfg(1);'
    'Vdc_ref = 750.0; C_pv = 470e-6; L_b = 5.0e-3; R_b = 0.15;'
    'C_dc = 1100e-6; R_bleed = 10000.0; Kp_dc = 40.0; Ki_dc = 400.0; Kp_i = 8.0;'
    'V_oc = 600.0; I_sc = 12.9; V_mpp = 500.0; I_mpp = 12.0;'
    'Vth = (V_mpp - V_oc)/log((I_sc - I_mpp)/I_sc);'
    'I0  = I_sc/(exp(V_oc/Vth) - 1.0); P_mpp0 = V_mpp*I_mpp;'
    'G_irr = ev(8); conn = ev(9); P_inst = sync_o(5);'
    'V_pv = s_pv(1); I_b = s_pv(2); V_dc = s_pv(3); int_dc = s_pv(4); P_act_lp = s_pv(5);'
    'P_act_lp = P_act_lp + (Ts / 0.010)*(P_inst - P_act_lp);'
    'i_dc_inv = 0.0;'
    'if conn >= 0.5, i_dc_inv = P_inst / max(V_dc, 50.0); end'
    'I_ph = I_sc * (G_irr / 1000.0);'
    'I_pv = max(0.0, I_ph - I0*(exp(min(V_pv/Vth, 30.0)) - 1.0));'
    'err_dc = Vdc_ref - V_dc;'
    '% PASS2B_COND_INT_AW conditional integration anti-windup'
    'if ~(V_dc > 1.05*Vdc_ref && err_dc < 0.0)'
    '    int_dc = min(15.0, max(-15.0, int_dc + Ts*err_dc));'
    'end'
    'P_req  = min(1.03*P_mpp0*(G_irr/1000.0), max(0.0, P_act_lp + Kp_dc*err_dc + Ki_dc*int_dc));'
    'Ib_ref = min(1.02*I_ph, max(0.0, P_req / max(V_pv, 100.0)));'
    'd_ff   = 1.0 - V_pv / max(V_dc, V_pv + 10.0);'
    'd_b    = min(0.85, max(0.0, d_ff + Kp_i*(Ib_ref - I_b)/max(V_dc, 100.0)));'
    'V_pv   = min(610.0, max(100.0, V_pv + Ts*(I_pv - I_b)/C_pv));'
    'I_b    = max(0.0, I_b + Ts*(V_pv - R_b*I_b - (1.0 - d_b)*V_dc)/L_b);'
    'i_chop = 0.0;'
    'if V_dc > 1.05*Vdc_ref, i_chop = (V_dc - 1.05*Vdc_ref)/2.0; end'
    'V_dc   = min(1200.0, max(200.0, V_dc + Ts*((1.0-d_b)*I_b - i_dc_inv - V_dc/R_bleed - i_chop)/C_dc));'
    's_pv_next = [V_pv; I_b; V_dc; int_dc; P_act_lp; i_chop];'
    'end'
    }, newline);
end

function s = code_lcl_cm()
s = strjoin({
    'function [s_lcl_next, s_cm_next, cm_o] = fcn(ev, v_inv, sw_abc, s_pv, s_lcl, s_cm, sync_o, cfg)'
    '% A-Stable Trapezoidal 3-Phase LCL + Co-Simulated Common-Mode Network'
    'Ts = cfg(1); SCR = cfg(5); XR = cfg(6);'
    'cap_mis = cfg(12); unb_frac = cfg(13); t_dead = cfg(14);'
    'C_pvg = cfg(15); R_gnd = cfg(16);'
    'Vn_LL = 400.0; Pn = 5000.0; wn = 2.0*pi*50.0; fsw = 15000.0;'
    'Ls = 3.6e-3; Rs = 0.09; Lg = 1.8e-3; Rg = 0.06; Cf = 4.7e-6; Rc = 5.3;'
    'C_half = 2200e-6; Zb = Vn_LL^2/Pn; Zg = Zb/SCR;'
    'R_line = Zg/sqrt(1.0 + XR^2); L_line = R_line*XR/wn;'
    'Lg_t = Lg + L_line; Rg_t = Rg + R_line;'
    'Lv = 10.0*Lg; Rv = 10.0*Rg;'
    'vg = ev(1:3); conn = ev(9); V_dc = s_pv(3); e_ref = sync_o(1:3);'
    'i_s = s_lcl(1:3); i_g = s_lcl(4:6); v_c = s_lcl(7:9);'
    'v_inv_p = s_lcl(10:12); vg_p = s_lcl(13:15); i_v = s_lcl(16:18);'
    'if conn < 0.5'
    '    i_v = (Lv*i_v + Ts*(e_ref - vg)) / (Lv + Ts*Rv);'
    '    i_s = [0.0;0.0;0.0]; i_g = [0.0;0.0;0.0]; v_c = [0.0;0.0;0.0];'
    'else'
    '    A = [-(Rs+Rc)/Ls, Rc/Ls, -1.0/Ls; Rc/Lg_t, -(Rg_t+Rc)/Lg_t, 1.0/Lg_t; 1.0/Cf, -1.0/Cf, 0.0];'
    '    B1 = [1.0/Ls; 0.0; 0.0]; B2 = [0.0; -1.0/Lg_t; 0.0];'
    '    M  = eye(3) - 0.5*Ts*A;'
    '    Mp = eye(3) + 0.5*Ts*A;'
    '    for ph = 1:3'
    '        xk = [i_s(ph); i_g(ph); v_c(ph)];'
    '        rhs = Mp*xk + 0.5*Ts*(B1*(v_inv(ph)+v_inv_p(ph)) + B2*(vg(ph)+vg_p(ph)));'
    '        xn = M \ rhs;'
    '        i_s(ph) = xn(1); i_g(ph) = xn(2); v_c(ph) = xn(3);'
    '    end'
    'end'
    's_lcl_next = [i_s; i_g; v_c; v_inv; vg; i_v];'
    '% Co-simulated CM network (driven live by sw_abc and i_s)'
    'i_cm_flt = s_cm(1); v_cm_flt = s_cm(2); dv_top = s_cm(3); dv_bot = s_cm(4);'
    'i_cm_nl  = s_cm(5); q_cm_nl  = s_cm(6);'
    'L_cm = (Ls + Lg)/3.0; R_cm = (Rs + Rg)/3.0 + R_gnd;'
    'Ac = [-R_cm/L_cm, -1.0/L_cm; 1.0/C_pvg, 0.0]; Bc = [1.0/L_cm; 0.0];'
    'Mc = eye(2) - 0.5*Ts*Ac; Mcp = eye(2) + 0.5*Ts*Ac;'
    'v_cm_f_drv = V_dc*((sw_abc(1)+sw_abc(2)+sw_abc(3))/3.0 - 0.5);'
    'xf = Mc \ (Mcp*[i_cm_flt; v_cm_flt] + Ts*Bc*v_cm_f_drv);'
    'i_cm_flt = xf(1); v_cm_flt = xf(2);'
    'C_top = C_half*(1.0 + cap_mis); C_bot = C_half*(1.0 - cap_mis);'
    'i_n_res = unb_frac*(i_s(1)+i_s(2)+i_s(3));'
    'i_n_leg = unb_frac*(sw_abc(1)*i_s(1)+sw_abc(2)*i_s(2)+sw_abc(3)*i_s(3) - 0.5*(i_s(1)+i_s(2)+i_s(3)));'
    'i_n_eff = i_n_res + i_n_leg;'
    'i_bal   = -0.15*(dv_top - dv_bot);'
    'dv_top  = min(50.0, max(-50.0, dv_top + Ts*( 0.5*i_n_eff + i_bal)/C_top));'
    'dv_bot  = min(50.0, max(-50.0, dv_bot + Ts*(-0.5*i_n_eff - i_bal)/C_bot));'
    's1 = 0.0; if i_s(1)>0, s1=1.0; elseif i_s(1)<0, s1=-1.0; end'
    's2 = 0.0; if i_s(2)>0, s2=1.0; elseif i_s(2)<0, s2=-1.0; end'
    's3 = 0.0; if i_s(3)>0, s3=1.0; elseif i_s(3)<0, s3=-1.0; end'
    'dv_dt   = t_dead*fsw*V_dc*(s1+s2+s3)/3.0;'
    'v_cm_nl_drv = 0.5*(dv_top - dv_bot) + dv_dt;'
    'xn2 = Mc \ (Mcp*[i_cm_nl; q_cm_nl] + Ts*Bc*v_cm_nl_drv);'
    'i_cm_nl = xn2(1); q_cm_nl = xn2(2);'
    'i_Ln = i_n_eff + i_bal;'
    'dVcap = dv_top - dv_bot;'
    's_cm_next = [i_cm_flt; v_cm_flt; dv_top; dv_bot; i_cm_nl; q_cm_nl];'
    'cm_o = [i_cm_flt; i_cm_nl; v_cm_f_drv; v_cm_nl_drv; i_Ln; dVcap];'
    'end'
    }, newline);
end
# 5 kW Transformerless PV Synchronverter (Unified Simulink + EMT Audit Suite)

Canonical simulation models, 5 kW-native TD3 adaptive inertia supervisor weights, Pass 1/Pass 2 audit scripts, and figure-generation pipeline.

## Authors & Affiliation

- **Raju Bahardar** (Corresponding author: `rajubahardar7@gmail.com`)
- **Anil Panjiyar**
- Department of Electrical Engineering, Pulchowk Campus, Lalitpur, Nepal

## Repository Contents

- `PV_Sync_5kW_Unified.slx` - Unified 5 kW Simulink model (R2024b schema)
- `build_pv_sync_5kw.m` - Programmatic builder for `PV_Sync_5kW_Unified.slx`
- `run_pv_sync_5kw_outputs.m` - Unified Simulink benchmark and audit runner
- `run_optionC_5kw_v6.m` - Standalone EMT benchmark suite (strong/weak grid, FRT, CM, stability)
- `sim_5kw_emt_p2.m` - Pass 2 EMT solver with conditional-integration anti-windup
- `train_td3_5kw_native.m` - 5 kW-native TD3 training script
- `td3_5kw_native_best_weights.mat` - Trained 5 kW-native TD3 actor weights (~141 KB)
- `run_pass1_audit_and_fix.m`, `run_pass2_sweeps.m`, `run_pass2b_export.m` - Pass 1 & Pass 2 verification sweeps
- `fix_canonical_pipeline.m`, `replot_canonical_step3.m`, `rebuild_all_8_ieee_figs.m`, `save_ieee_pdf.m` - Figure and canonical-number pipeline

## Cached Simulation Data (Release `v1.0.0` / Zenodo)

Large `.mat` caches are excluded from Git history and hosted under **Releases (`v1.0.0`)** (`https://github.com/Rajubahardar/pv-sync-5kw/releases/tag/v1.0.0`; Zenodo DOI to be added after release):

- `canonical_results.mat` (59.87 MB) - place in repo root
- `cm_data_synced.mat` (1.38 MB) - place in canonical_release/
- `pass1_audit_results.mat` (15.41 MB) - place in repo root
- `pass2_audit_results.mat` (1.92 MB) - place in repo root
- `pass2_flt_signed.mat` (1.82 MB) - place in repo root
- `pass2b_results.mat` (52.72 MB) - place in repo root
- `sim_cache.mat` (67.6 MB) - place in repo root

## Quick Start

1. Download the release `.mat` assets above into their target folders (optional if re-running simulations from scratch).
2. In MATLAB, `cd` into this repository folder and run:

```matlab
addpath(pwd);
rebuild_all_8_ieee_figs   % Regenerates all 8 vector PDFs + 300-DPI PNGs in canonical_release/
run_pv_sync_5kw_outputs   % Runs the unified Simulink model verification suite
```

## Verified Environment & Runtime

- **MATLAB:** `24.2.0.2806996 (R2024b) Update 3`
- **OS:** Microsoft Windows 11 Pro Version 10.0 (Build 26300)
- **Key Toolboxes (all v24.2 / R2024b):** Simulink, Simscape, Simscape Electrical, Stateflow, Control System Toolbox, Signal Processing Toolbox, Deep Learning Toolbox, Reinforcement Learning Toolbox, Optimization Toolbox, Robust Control Toolbox (Parallel Computing Toolbox optional)
- **Measured Runtime:**
  - `rebuild_all_8_ieee_figs` (all 8 vector PDFs + 300-DPI PNGs, clean `restoredefaultpath`): **40.4 s**

## Citation & License

Released under the [MIT License](LICENSE). See [CITATION.cff](CITATION.cff) for citation metadata.
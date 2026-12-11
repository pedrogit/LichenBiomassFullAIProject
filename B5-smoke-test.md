# B5: real Biomass_core smoke test

This opt-in test runs the checked-out project modules on a fixed 25 km square in area 5 of the previous coupled drainage runs. It checks initialization and two succession updates (years 0, 10, and 20). It is not called by `setup_biomass_core_project.R` and does not change the production configuration.

## Run

Use a fresh R 4.5.3 session with the project library. From the project root, choose a **new** run directory. The runner reads the local source rasters in place and keeps writable inputs, checksum registrations, caches, and outputs separate.

```r
source("LichenBiomassFullAIProject/b5-smoke.R")
result <- runB5Smoke(projectRoot = ".", runDir = "C:/path/to/new-b5-run")
```

The test uses the local SCANFI, CWIM, and supporting Biomass inputs, with prepared area 5 biomass, land cover, and species cover rasters. It also needs the fitted drainage model and prepared predictors from `area_05_coupled_provincial_20261203-172828-6288` in `outputs/` and `cache/`. The saved species coverage replaces the `Biomass_speciesData` download and preparation step; `Biomass_borealDataPrep` and `Biomass_core` still initialize and run normally with the supplied data. The runner reports missing files and does not install dependencies. It runs the standard lichen initialization fit, but does not refit drainage or regenerate its terrain predictors.

The run directory contains the study-area polygon, input and module fingerprints, observation snapshots, and completed event trace. `passed.rds` is written only if the checks pass. On failure, keep the directory and inspect the console error and any snapshots. To investigate repeatability, run again in a separate directory and compare the results. Map equality is diagnostic, not a pass criterion:

```r
repeatResult <- runB5Smoke(projectRoot = ".", runDir = "C:/path/to/new-b5-repeat")
all.equal(result, repeatResult, tolerance = 1e-8)
```

The test checks event order, spruce refinement, matching map grids, and that lichen receives the current refined forest and nonforest maps. It is not an exact-map regression, does not measure ecological accuracy, and does not replace the broader ten-area execution checks or B6 validation at independent or geographically held-out sites.

## Verification and repeatability (2026-12-11)

The first two real-module runs matched at a tolerance of `1e-8`. Two later runs of the final runner also passed at years 0, 10, and 20 on the 11,025-cell grid. Their completed event traces and nonforest maps matched, and lichen received the current maps at every check. Their forest, drainage, and lichen maps did not match at `1e-8`.

At year 0, the forest map entering drainage was identical between the final runs. Predicting with the archived drainage model and reconstructed predictors showed that all 13 cells where the saved drainage maps disagreed had exactly 250 votes for poorly drained and 250 for well drained. Of the 8,706 cells with complete predictors, 24 had tied votes; both saved maps agreed with the majority vote at every non-tied cell. The prediction code does not enforce a deterministic tie-breaker.

The saved initialization artifacts also show a separate upstream difference: the input stand-age rasters and pixel tables matched, but 16 of 66 imputed pixels received different ages. The cause was not established. At years 10 and 20, the forest maps already differed before drainage refinement. Deterministic drainage tie-breaking alone would therefore not make the full run repeatable.

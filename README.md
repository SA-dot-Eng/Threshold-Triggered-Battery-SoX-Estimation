# Threshold-Triggered Battery SoX Estimation

[![tests](https://github.com/SA-dot-Eng/Threshold-Triggered-Battery-SoX-Estimation/actions/workflows/tests.yml/badge.svg)](https://github.com/SA-dot-Eng/Threshold-Triggered-Battery-SoX-Estimation/actions/workflows/tests.yml)

Battery state estimation (SoC, SoH, SoE and RUL) for 18650 lithium-ion cells from the NASA PCoE ageing dataset, built as an end-to-end pipeline: Python ETL, a MySQL data model with SQL label views, and machine-learning models in Python with a threshold-triggered correction step.

> **Status:** all items on the [Roadmap](#roadmap) are complete: the data pipeline, the label views, the threshold-triggered SoC model and its threshold study, SoH and RUL estimation, a PyTorch LSTM comparison, and unit tests run by GitHub Actions.

![Capacity fade of the NASA PCoE cells](results/figures/capacity_fade.png)

## Why this project

Battery management systems must estimate a cell's state in real time while the cell ages. A model trained on a fresh cell slowly loses accuracy as capacity fades. This project rebuilds, in Python and SQL, a lightweight approach to that problem: a small model is trained once and frozen, its error is monitored every cycle, and a residual corrector is refit **only when the error crosses a threshold**, instead of retraining the whole model as the battery ages.

## Pipeline

```
NASA .mat files ──► Python ETL ──► CSV ──► MySQL tables ──► SQL label views ──► pandas ──► models
 (data/raw)        export_csv.py         01_schema.sql      03–05_*.sql         db.py
                                         02_load_data.sql
```

| Stage | What it does | Files |
| --- | --- | --- |
| Extract and transform | Reads the MATLAB files and builds four relational tables | `src/battery_sox/export_csv.py` |
| Data model | Tables with primary, foreign, unique and check constraints | `sql/01_schema.sql` |
| Load | Bulk-loads the CSVs with row-count checks | `sql/02_load_data.sql` |
| State of health | Capacity fade and SoH per discharge cycle | `sql/03_capacity_soh.sql` |
| Remaining useful life | End of life per cell and RUL per discharge cycle | `sql/04_rul.sql` |
| State of charge and energy | Coulomb counting per sample | `sql/05_soc_soe.sql` |
| Python access | Database connection read from a local `.env` file | `src/battery_sox/db.py` |
| Exploration | Data structure and label plots | `notebooks/01_*`, `notebooks/02_*` |
| SoC modelling | Frozen baseline tree, threshold-triggered correction and threshold study | `notebooks/03_baseline_soc.ipynb` |
| LSTM comparison | PyTorch LSTM SoC baseline trained on the same split | `notebooks/05_lstm_soc.ipynb` |
| SoH and RUL | Health indicators, leave-one-cell-out SoH model with threshold-triggered recalibration, RUL forecasting | `notebooks/04_soh_rul.ipynb` |
| Model code | Frozen baseline and threshold-triggered correction as reusable functions | `src/battery_sox/model.py` |
| Tests | Unit tests on synthetic data, run with `pytest` locally and by GitHub Actions on every push | `tests/test_model.py`, `.github/workflows/tests.yml` |

## Dataset

NASA PCoE Li-ion Battery Ageing Dataset, cells **B0005, B0006, B0007 and B0018**: 18650 cells with a rated capacity of 2.0 Ah, cycled through charge, constant-current discharge (2 A) and impedance measurements until the capacity faded by 30% (2.0 Ah to 1.4 Ah).

| Table | Rows | Content |
| --- | ---: | --- |
| `cells` | 4 | one row per cell |
| `cycles` | 2,167 | 644 charge, 636 discharge and 887 impedance cycles |
| `discharge_samples` | 185,721 | time, voltage, current and temperature during each discharge |
| `impedance` | 887 | electrolyte resistance (Re) and charge-transfer resistance (Rct) |

The raw data is not included in this repository. Download it from the [NASA Open Data Portal](https://data.nasa.gov/dataset/li-ion-battery-aging-datasets) and place `B0005.mat`, `B0006.mat`, `B0007.mat` and `B0018.mat` in `data/raw/`.

## Labels

All labels are computed in SQL as views, so every model reads the same, reproducible targets.

| Label | Definition | View |
| --- | --- | --- |
| SoH | capacity / rated capacity, and capacity / the cell's first capacity | `capacity_fade` |
| RUL | discharge cycles left until capacity first drops below 1.4 Ah | `rul_labels` |
| SoC | 1 − charge removed so far / the cycle's measured capacity | `soc_soe_labels` |
| SoE | 1 − energy removed so far / the cycle's total energy | `soc_soe_labels` |

End of life is reached at discharge 125 (B0005), 109 (B0006) and 97 (B0018). B0007 never drops below 1.4 Ah in the dataset, so its RUL is stored as NULL (unknown) rather than 0.

![SoC and SoE during the first discharge of B0005](results/figures/soc_soe_one_discharge.png)

## Results: SoC estimation

A regression tree (depth 8) is trained on the first 10 discharges of each cell, using only voltage, current and temperature, and then frozen. As the cells age, its error grows. The threshold-triggered version keeps the same frozen tree and adds a small gradient-boosting corrector (50 trees, depth 3), which is refit on a single discharge only when that discharge's RMSE exceeds 2%.

| Cell | Frozen baseline RMSE | Threshold-triggered RMSE | Error reduction | Refits / aged discharges |
| --- | ---: | ---: | ---: | ---: |
| B0005 | 10.14% | 1.26% | 87.57% | 14 / 158 |
| B0006 | 18.20% | 1.67% | 90.82% | 43 / 158 |
| B0007 | 4.70% | 1.18% | 74.89% | 9 / 158 |
| B0018 | 7.60% | 1.49% | 80.39% | 21 / 122 |

Mean RMSE over all discharges after the 10 training discharges. Each discharge's error is measured before any refit on it, so every value reflects data the model had not learned from. The number of refits follows how fast each cell ages: B0006, which fades most, needs 43; B0007, which fades least, needs 9.

![B0005: frozen baseline vs threshold-triggered correction](results/figures/b0005_triggered_vs_baseline.png)

**Choosing the threshold.** Sweeping it from 1% to 10% shows the trade-off between accuracy and computation. Lowering it from 2% to 1% triples the refits (87 to 268) for only 0.26 percentage points lower error, while even a 10% threshold (6 refits in total) cuts the frozen baseline's mean error from 10.31% to 4.16%. 2% sits at the knee of the curve.

| Threshold | Mean RMSE (aged discharges) | Refits (all cells) |
| ---: | ---: | ---: |
| 1% | 1.13% | 268 |
| 2% | 1.39% | 87 |
| 3% | 1.79% | 32 |
| 5% | 2.41% | 16 |
| 10% | 4.16% | 6 |

![Threshold trade-off](results/figures/threshold_tradeoff.png)

**Is a bigger model enough?** To test whether the drift is just a weakness of the small tree, a PyTorch LSTM (32 hidden units, 4,769 parameters) was trained on the same first 10 discharges. Instead of a single sample it reads the last 10 samples (voltage, current and temperature, standardised with training statistics only). Its pooled test RMSE is 11.84%, compared with 14.08% for the frozen tree (training RMSE 0.88% vs 0.85%).

| Cell | Frozen tree | Frozen LSTM | Threshold-triggered tree |
| --- | ---: | ---: | ---: |
| B0005 | 10.14% | 7.52% | 1.26% |
| B0006 | 18.20% | 15.85% | 1.67% |
| B0007 | 4.70% | 4.75% | 1.18% |
| B0018 | 7.60% | 7.10% | 1.49% |

Mean per-discharge RMSE over the aged discharges, as above. The LSTM reduces the frozen tree's error by up to 26% (B0005) and performs about the same on B0007, but it still drifts as the cells age. The threshold-triggered tree is about 4 to 9.5 times more accurate than the LSTM on every cell: adapting to ageing matters more than a more complex model.

## Results: SoH and RUL estimation

**SoH from the first 10 minutes of a discharge.** Three health indicators are taken from the start of each discharge: the time until the voltage falls to 3.8 V, the voltage after 300 s, and the temperature rise over the first 600 s. Their correlation with SoH is 0.92, 0.86 and −0.54. The first two carry largely the same information (correlation 0.96 with each other), while the temperature rise adds an independent clue. A linear regression maps them to SoH and is tested **leave-one-cell-out**: trained on three cells and tested on the fourth, which it has never seen.

On top of the model, the same threshold-triggered idea is applied as a simple offset: whenever a reference SoH (from a full discharge) shows an error above 2 percentage points, the difference is stored and added to later estimates.

| Cell | Linear model RMSE | With threshold-triggered recalibration | Recalibrations |
| --- | ---: | ---: | ---: |
| B0005 | 1.36% | 1.12% | 9 / 168 |
| B0006 | 6.33% | 1.82% | 26 / 168 |
| B0007 | 1.53% | 1.30% | 12 / 168 |
| B0018 | 6.52% | 1.59% | 19 / 132 |

B0005 and B0007 age like the training cells and are estimated well by the model alone. B0006 (fastest ageing) and B0018 (its own capacity pattern) fall outside what the other cells show; the recalibration brings their error down from over 6% to under 2%.

![SoH estimation](results/figures/soh_estimation.png)

**RUL forecasting.** The remaining discharges until 70% SoH are forecast from discharge 30 onwards for the three cells that reach end of life (B0007 never does). Two methods are compared, both using only past data:

- **Straight-line trend:** a line fitted through the cell's own SoH history, extended to 70%.
- **Learned from the other cells:** a linear regression from the smoothed SoH (mean of the last 10 estimates) to RUL, trained on the other cells (leave-one-cell-out).

| Cell | Trend, mean error (all) | Learned, mean error (all) | Trend, last 30 discharges | Learned, last 30 discharges |
| --- | ---: | ---: | ---: | ---: |
| B0005 | 105.8 | 8.7 | 4.4 | 2.7 |
| B0006 | 11.0 | 9.8 | 11.8 | 6.3 |
| B0018 | 8.1 | 5.0 | 4.2 | 4.1 |

Mean absolute error in discharges. Early in life a cell's SoH is almost flat, so the straight-line trend divides by a near-zero slope and forecasts hundreds of discharges too many (B0005). Learning the relationship between health and remaining life from other cells avoids this and improves every cell. With only two training cells per test, these results are indicative; more cells would strengthen them.

![RUL forecast](results/figures/rul_forecast.png)

## Getting started

Requirements: Python 3.12+, MySQL 8, Git.

```bash
git clone https://github.com/SA-dot-Eng/Threshold-Triggered-Battery-SoX-Estimation.git
cd Threshold-Triggered-Battery-SoX-Estimation
python -m venv .venv
source .venv/Scripts/activate      # Windows (Git Bash); on Linux/macOS: source .venv/bin/activate
pip install -r requirements.txt
```

1. **Database:** run `sql/00_setup.sql` as the MySQL root user. It creates the `battery_sox` database and enables local file loading. Create a MySQL user with access to `battery_sox`.
2. **Settings:** copy `.env.example` to `.env` and fill in your MySQL user and password. `.env` is ignored by Git and never committed.
3. **Schema:** run `sql/01_schema.sql`.
4. **Export:** `python src/battery_sox/export_csv.py` writes the four CSV files to `data/processed/`.
5. **Load and labels:** run `sql/02_load_data.sql` (edit the file paths at the top to match your clone), then `03`, `04` and `05`.
6. **Check:** `python src/battery_sox/db.py` prints the first rows of the `capacity_fade` view.
7. **Tests:** `pytest` runs the unit tests (no database needed).

## Project structure

```
├── data/
│   ├── raw/              NASA .mat files (not committed)
│   └── processed/        generated CSV files (not committed)
├── notebooks/            exploration, label plots, SoC (tree and LSTM), SoH and RUL models
├── results/figures/      figures used in this README
├── sql/                  database setup, schema, load and label views (run in order)
├── src/battery_sox/      Python package: ETL, database access and SoC models
├── tests/                unit tests (pytest)
├── .env.example          template for local database settings
├── pyproject.toml        project and pytest settings
└── requirements.txt
```

## Roadmap

- [x] Python ETL from the NASA MATLAB files
- [x] Relational MySQL schema and bulk load with checks
- [x] SQL label views: SoH, RUL, SoC and SoE
- [x] Python–MySQL connection and first label plots
- [x] Time-based train/test split (first 10 discharges vs later ones)
- [x] Frozen baseline SoC model (scikit-learn regression tree)
- [x] Threshold-triggered gradient-boosting residual corrector for SoC
- [x] Threshold sensitivity study (accuracy vs number of refits)
- [x] Move the model code from notebooks into `src/` with unit tests
- [x] SoH and RUL estimation (health indicators, leave-one-cell-out, threshold-triggered recalibration)
- [x] PyTorch LSTM baseline for comparison
- [x] GitHub Actions to run the tests automatically

## Tools

Python (pandas, NumPy, SciPy, scikit-learn, PyTorch, SQLAlchemy, matplotlib, pytest) · MySQL 8 · Git/GitHub · GitHub Actions · PyCharm.

## Development note

This project was developed with AI assistance (Claude) for step-by-step guidance and code review. The design decisions, implementation and validation of the results are my own.

## Data citation

B. Saha and K. Goebel (2007). "Battery Data Set", NASA Prognostics Data Repository, NASA Ames Research Center, Moffett Field, CA.

## Author

**Sadia Ali**, PhD candidate in Automotive Engineering for Intelligent Mobility (University of Bologna/University of Parma), working on data-driven battery state estimation and its deployment on embedded hardware.

## License

Code released under the [MIT License](LICENSE). The NASA dataset is subject to its own terms of use.

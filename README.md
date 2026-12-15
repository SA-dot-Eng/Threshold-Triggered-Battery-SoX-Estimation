# Threshold-Triggered Battery SoX Estimation

[![tests](https://github.com/SA-dot-Eng/Threshold-Triggered-Battery-SoX-Estimation/actions/workflows/tests.yml/badge.svg)](https://github.com/SA-dot-Eng/Threshold-Triggered-Battery-SoX-Estimation/actions/workflows/tests.yml)

Battery state estimation (SoC, SoH, SoE and RUL) for 18650 lithium-ion cells from the NASA PCoE ageing dataset, built as an end-to-end pipeline: Python ETL, a MySQL data model with SQL label views, and machine-learning models in Python with a threshold-triggered correction step.

> **Status:** work in progress. The data pipeline, the label views, the threshold-triggered SoC model, its threshold study, its unit tests and automated testing with GitHub Actions are complete; SoH/RUL estimation and a PyTorch LSTM baseline are next (see [Roadmap](#roadmap)).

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
├── notebooks/            exploration, label plots and SoC models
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
- [ ] SoH and RUL estimation
- [ ] PyTorch LSTM baseline for comparison
- [x] GitHub Actions to run the tests automatically

## Tools

Python (pandas, SciPy, scikit-learn, SQLAlchemy, matplotlib, pytest) · MySQL 8 · Git/GitHub · PyCharm. Planned: PyTorch.

## Development note

This project was developed with AI assistance (Claude) for step-by-step guidance and code review. The design decisions, implementation and validation of the results are my own.

## Data citation

B. Saha and K. Goebel (2007). "Battery Data Set", NASA Prognostics Data Repository, NASA Ames Research Center, Moffett Field, CA.

## Author

**Sadia Ali**, PhD candidate in Automotive Engineering for Intelligent Mobility (University of Bologna/University of Parma), working on data-driven battery state estimation and its deployment on embedded hardware.

## License

Code released under the [MIT License](LICENSE). The NASA dataset is subject to its own terms of use.

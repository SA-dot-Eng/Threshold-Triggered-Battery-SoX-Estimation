"""Unit tests for battery_sox.model, using small synthetic data."""

import pandas as pd

from battery_sox.model import TRAIN_CYCLES, run_triggered, train_baseline


def make_fake_cell(n_discharges: int = 15, n_samples: int = 20) -> pd.DataFrame:
    """Build a fake cell whose voltage drops a little with every discharge."""
    rows = []
    for k in range(1, n_discharges + 1):
        for i in range(n_samples):
            soc = 1 - i / (n_samples - 1)
            rows.append({
                "cell_id": "FAKE",
                "discharge_number": k,
                "voltage_v": 3.0 + 1.2 * soc - 0.01 * k,
                "current_a": -2.0,
                "temperature_c": 24 + 5 * (1 - soc),
                "soc": soc,
            })
    return pd.DataFrame(rows)


def test_one_row_per_discharge():
    cell = make_fake_cell(n_discharges=15)
    model = train_baseline(cell)
    result = run_triggered(model, cell)
    assert len(result) == 15
    assert list(result.columns) == ["discharge_number", "rmse", "triggered"]


def test_no_refit_during_training_cycles():
    cell = make_fake_cell()
    model = train_baseline(cell)
    result = run_triggered(model, cell, threshold=0.0)
    training = result[result["discharge_number"] <= TRAIN_CYCLES]
    assert not training["triggered"].any()


def test_huge_threshold_never_refits():
    cell = make_fake_cell()
    model = train_baseline(cell)
    result = run_triggered(model, cell, threshold=1.0)
    assert result["triggered"].sum() == 0


def test_baseline_learns_training_data():
    cell = make_fake_cell()
    model = train_baseline(cell)
    result = run_triggered(model, cell, threshold=1.0)
    training = result[result["discharge_number"] <= TRAIN_CYCLES]
    assert training["rmse"].max() < 0.05
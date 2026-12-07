"""SoC models: a frozen baseline tree and the threshold-triggered correction.

The baseline is a regression tree trained once on the first discharges of each
cell (fresh battery) and then frozen. The threshold-triggered correction keeps
that tree and refits a small gradient-boosting corrector on a single discharge
whenever that discharge's RMSE exceeds a threshold.
"""

import pandas as pd
from sklearn.ensemble import GradientBoostingRegressor
from sklearn.metrics import root_mean_squared_error
from sklearn.tree import DecisionTreeRegressor

FEATURES = ["voltage_v", "current_a", "temperature_c"]
TARGET = "soc"
TRAIN_CYCLES = 10
THRESHOLD = 0.02


def train_baseline(data: pd.DataFrame) -> DecisionTreeRegressor:
    """Train the baseline tree on the first TRAIN_CYCLES discharges of each cell.

    Parameters
    ----------
    data : pd.DataFrame
        Discharge samples with the FEATURES, TARGET and discharge_number columns.

    Returns
    -------
    DecisionTreeRegressor
        The trained (and from now on frozen) tree.
    """
    train = data[data["discharge_number"] <= TRAIN_CYCLES]
    model = DecisionTreeRegressor(max_depth=8, random_state=0)
    model.fit(train[FEATURES], train[TARGET])
    return model


def run_triggered(
    model: DecisionTreeRegressor,
    cell: pd.DataFrame,
    threshold: float = THRESHOLD,
) -> pd.DataFrame:
    """Run the threshold-triggered correction on one cell, discharge by discharge.

    Parameters
    ----------
    model : DecisionTreeRegressor
        The frozen baseline tree.
    cell : pd.DataFrame
        All discharge samples of one cell.
    threshold : float
        RMSE above which the corrector is refit (0.02 = 2%).

    Returns
    -------
    pd.DataFrame
        One row per discharge: its RMSE and whether it triggered a refit.
    """
    corrector = None
    results = []

    for n, cycle in cell.groupby("discharge_number"):
        pred = model.predict(cycle[FEATURES])
        if corrector is not None:
            pred = pred + corrector.predict(cycle[FEATURES])

        rmse = root_mean_squared_error(cycle[TARGET], pred)

        triggered = bool(n > TRAIN_CYCLES and rmse > threshold)
        if triggered:
            residual = cycle[TARGET] - model.predict(cycle[FEATURES])
            corrector = GradientBoostingRegressor(
                n_estimators=50, max_depth=3, random_state=0
            )
            corrector.fit(cycle[FEATURES], residual)

        results.append(
            {"discharge_number": n, "rmse": rmse, "triggered": triggered}
        )

    return pd.DataFrame(results)
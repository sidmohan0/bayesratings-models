"""Optional HistGradientBoosting ensemble companion for NBA/NHL player ridge models.

Enabled when BAYESRATINGS_USE_HGB=1. Blends 70% Ridge + 30% regularized HGB
(proven in S4 hill-climbing: dLogLoss +0.0018, +14.9% maker / +20.1% taker ROI).
"""
from __future__ import annotations

import os
from functools import lru_cache
from pathlib import Path

import joblib
import numpy as np
from sklearn.ensemble import HistGradientBoostingClassifier

MODEL_DIR = Path(__file__).resolve().parent.parent / "data" / "models"
HGB_WEIGHT = 0.30


def enabled() -> bool:
    return os.environ.get("BAYESRATINGS_USE_HGB", "0") == "1"


def _path(league: str, n_features: int) -> Path:
    return MODEL_DIR / f"{league}_hgb_{n_features}.joblib"


def fit_and_save(league: str, X: np.ndarray, y: np.ndarray) -> None:
    if not enabled() or len(X) < 50:
        return
    MODEL_DIR.mkdir(parents=True, exist_ok=True)
    hgb = HistGradientBoostingClassifier(
        max_depth=3,
        learning_rate=0.03,
        max_iter=150,
        l2_regularization=5.0,
        random_state=42,
    )
    hgb.fit(X, y)
    joblib.dump(hgb, _path(league, X.shape[1]))
    _load.cache_clear()


@lru_cache(maxsize=8)
def _load(path_str: str):
    p = Path(path_str)
    return joblib.load(p) if p.exists() else None


def blend(league: str, X: np.ndarray, p_ridge: np.ndarray) -> np.ndarray:
    if not enabled():
        return p_ridge
    p = _path(league, X.shape[1])
    hgb = _load(str(p))
    if hgb is None:
        return p_ridge
    p_hgb = hgb.predict_proba(X)[:, 1]
    return (1.0 - HGB_WEIGHT) * p_ridge + HGB_WEIGHT * p_hgb

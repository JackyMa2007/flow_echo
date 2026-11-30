from __future__ import annotations

import json
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
import tensorflow as tf
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import accuracy_score
from sklearn.model_selection import train_test_split

FEATURE_NAMES = [
    "timeSin",
    "timeCos",
    "isStudy",
    "isClass",
    "durationNorm",
    "hasSmallGoal",
    "walkedBefore",
    "coffeeBefore",
    "musicBefore",
    "alone",
    "lowFrequencyNoise",
    "taskTypeCode",
]


def build_synthetic_dataset(seed: int = 20261130) -> tuple[np.ndarray, np.ndarray]:
    """生成可重复的演示训练数据；真实内测时可替换成本地导出的片段特征。"""
    rng = np.random.default_rng(seed)
    count = 320
    x = np.zeros((count, len(FEATURE_NAMES)), dtype=np.float32)

    x[:, 0] = rng.uniform(-1, 1, count)
    x[:, 1] = rng.uniform(-1, 1, count)
    x[:, 2] = rng.integers(0, 2, count)
    x[:, 3] = rng.integers(0, 2, count)
    x[:, 3] = np.where(x[:, 2] == 1, 0, x[:, 3])
    x[:, 4] = 1.0
    x[:, 5] = rng.integers(0, 2, count)
    x[:, 6] = rng.integers(0, 2, count)
    x[:, 7] = rng.integers(0, 2, count)
    x[:, 8] = rng.integers(0, 2, count)
    x[:, 9] = rng.integers(0, 2, count)
    x[:, 10] = rng.integers(0, 2, count)
    x[:, 11] = rng.uniform(0, 1, count)

    logits = (
        -1.8
        + 1.9 * x[:, 5]
        + 1.2 * x[:, 9]
        + 0.9 * x[:, 2]
        + 0.8 * x[:, 10]
        + 0.7 * x[:, 0]
        - 0.5 * x[:, 8]
        + 0.4 * x[:, 4]
    )
    probabilities = 1 / (1 + np.exp(-logits))
    y = rng.binomial(1, probabilities).astype(np.float32)
    return x, y


def train_model(x: np.ndarray, y: np.ndarray) -> tuple[LogisticRegression, dict[str, float]]:
    x_train, x_test, y_train, y_test = train_test_split(
        x,
        y,
        test_size=0.25,
        random_state=42,
        stratify=y,
    )
    classifier = LogisticRegression(max_iter=1000, random_state=42)
    classifier.fit(x_train, y_train)

    metrics = {
        "trainAccuracy": float(accuracy_score(y_train, classifier.predict(x_train))),
        "holdoutAccuracy": float(accuracy_score(y_test, classifier.predict(x_test))),
    }
    return classifier, metrics


def export_tflite(classifier: LogisticRegression, output_path: Path) -> None:
    model = tf.keras.Sequential(
        [
            tf.keras.layers.Input(shape=(len(FEATURE_NAMES),)),
            tf.keras.layers.Dense(
                1,
                activation="sigmoid",
                kernel_initializer=tf.constant_initializer(
                    classifier.coef_.reshape(-1, 1)
                ),
                bias_initializer=tf.constant_initializer(
                    classifier.intercept_.reshape(1)
                ),
            ),
        ]
    )
    converter = tf.lite.TFLiteConverter.from_keras_model(model)
    converter.optimizations = [tf.lite.Optimize.DEFAULT]
    output_path.write_bytes(converter.convert())


def main() -> None:
    tf.keras.utils.set_random_seed(42)
    x, y = build_synthetic_dataset()
    classifier, metrics = train_model(x, y)

    root = Path(__file__).resolve().parents[1]
    models_dir = root / "assets" / "models"
    work_dir = root / "work"
    models_dir.mkdir(parents=True, exist_ok=True)
    work_dir.mkdir(parents=True, exist_ok=True)

    model_path = models_dir / "flow_fingerprint.tflite"
    export_tflite(classifier, model_path)

    meta = {
        "version": "beta-v0.1",
        "featureCount": len(FEATURE_NAMES),
        "featureNames": FEATURE_NAMES,
        "trainingSamples": int(len(x)),
        "positiveSamples": int(y.sum()),
        "trainedAt": datetime.now(timezone.utc).isoformat(),
    }
    (models_dir / "flow_fingerprint_meta.json").write_text(
        json.dumps(meta, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )

    report = {
        **meta,
        "randomSeed": 42,
        "datasetSeed": 20261130,
        **metrics,
        "modelBytes": model_path.stat().st_size,
    }
    report_text = json.dumps(report, ensure_ascii=False, indent=2)
    (models_dir / "flow_fingerprint_report.json").write_text(
        report_text,
        encoding="utf-8",
    )
    (work_dir / "training_report.json").write_text(
        report_text,
        encoding="utf-8",
    )
    print(json.dumps(report, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()

# 总结：这个脚本用固定种子生成演示片段，训练可解释的逻辑回归，并把同样权重导出成手机可推理的 TFLite 模型。

"""Connection to the battery_sox MySQL database.

Reads the settings from the .env file in the project root.
"""

import os
from pathlib import Path

from dotenv import load_dotenv
from sqlalchemy import URL, Engine, create_engine

PROJECT_ROOT = Path(__file__).resolve().parents[2]


def get_engine() -> Engine:
    """Create a SQLAlchemy engine for the battery_sox database."""
    load_dotenv(PROJECT_ROOT / ".env")
    url = URL.create(
        "mysql+pymysql",
        username=os.environ["DB_USER"],
        password=os.environ["DB_PASSWORD"],
        host=os.environ["DB_HOST"],
        port=int(os.environ["DB_PORT"]),
        database=os.environ["DB_NAME"],
    )
    return create_engine(url)


if __name__ == "__main__":
    import pandas as pd

    engine = get_engine()
    df = pd.read_sql("SELECT * FROM capacity_fade LIMIT 5", engine)
    print(df)
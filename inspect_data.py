import pandas as pd
import glob

for path in glob.glob("data/*.csv"):
    df = pd.read_csv(path)
    print("=" * 60)
    print("FILE:", path)
    print("Rows:", len(df))
    print("Columns:", list(df.columns))
    print(df.head(3).to_string())
    print("Missing values:")
    print(df.isnull().sum())
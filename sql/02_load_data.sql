/*
 ==============================================================
 Load data - NASA Li-ion battery ageing dataset
 Loads the CSV files written by src/battery_sox/export_csv.py
 into the battery_sox tables. Run after 01_schema.sql.
 Note: the file paths below are absolute; edit them to match
 the location of your clone of the repository.
 ==============================================================
 */

USE battery_sox;

-- Empty the tables first so the script can be re-run safely.
-- Children before parents, because of the foreign keys.
DELETE FROM impedance;
DELETE FROM discharge_samples;
DELETE FROM cycles;
DELETE FROM cells;

-- -----------------------------------------------------------------
-- cells
-- -----------------------------------------------------------------
LOAD DATA LOCAL INFILE
    'D:/projects/Threshold-Triggered-Battery-SoX-Estimation/data/processed/cells.csv'
INTO TABLE cells
FIELDS TERMINATED BY ','
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(cell_id, rated_capacity_ah);

-- -----------------------------------------------------------------
-- cycles
-- -----------------------------------------------------------------
LOAD DATA LOCAL INFILE
    'D:/projects/Threshold-Triggered-Battery-SoX-Estimation/data/processed/cycles.csv'
INTO TABLE cycles
FIELDS TERMINATED BY ','
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(cycle_id, cell_id, cycle_number, cycle_type, ambient_temp_c, start_time, capacity_ah);

-- -----------------------------------------------------------------
-- discharge samples
-- -----------------------------------------------------------------
LOAD DATA LOCAL INFILE
    'D:/projects/Threshold-Triggered-Battery-SoX-Estimation/data/processed/discharge_samples.csv'
INTO TABLE discharge_samples
FIELDS TERMINATED BY ','
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(cycle_id, sample_number, time_s, voltage_v, current_a, temperature_c);

-- -----------------------------------------------------------------
-- impedance
-- -----------------------------------------------------------------
LOAD DATA LOCAL INFILE
    'D:/projects/Threshold-Triggered-Battery-SoX-Estimation/data/processed/impedance.csv'
INTO TABLE impedance
FIELDS TERMINATED BY ','
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(cycle_id, re_ohm, rct_ohm);

-- -----------------------------------------------------------------
-- Row-count check (expected: 4, 2167, 185721, 887)
-- -----------------------------------------------------------------
SELECT 'cells' AS table_name, COUNT(*) AS n_rows FROM cells
UNION ALL
SELECT 'cycles', COUNT(*) FROM cycles
UNION ALL
SELECT 'discharge_samples', COUNT(*) FROM discharge_samples
UNION ALL
SELECT 'impedance', COUNT(*) FROM impedance;

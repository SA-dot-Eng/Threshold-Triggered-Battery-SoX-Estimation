/*
 ==============================================================
 Remaining useful life (RUL)
 Creates the view rul_labels: one row per discharge cycle with
 the cell's end-of-life (EOL) discharge number and the RUL in
 discharge cycles.
 EOL: 30% fade from the 2.0 Ah rated capacity (1.4 Ah), the
 criterion used by NASA for this dataset.
 Cells that never reach EOL (B0007) get NULL: RUL unknown.
 Run after 03_capacity_soh.sql.
 ==============================================================
 */

USE battery_sox;

CREATE OR REPLACE VIEW rul_labels AS
WITH end_of_life AS (
    SELECT cell_id, MIN(discharge_number) AS eol_discharge_number
    FROM capacity_fade
    WHERE capacity_ah < 1.4
    GROUP BY cell_id
)
SELECT f.cell_id, f.cycle_id, f.discharge_number, f.capacity_ah,
       e.eol_discharge_number,
       -- ROW_NUMBER() is unsigned; cast to SIGNED so the
       -- subtraction may go negative before GREATEST clips it to 0
       GREATEST(CAST(e.eol_discharge_number AS SIGNED)
                - CAST(f.discharge_number AS SIGNED), 0) AS rul_cycles
FROM capacity_fade AS f
LEFT JOIN end_of_life AS e ON f.cell_id = e.cell_id;

-- Check: EOL per cell (expected: B0005 125, B0006 109, B0007 NULL, B0018 97)
SELECT cell_id, MAX(eol_discharge_number) AS eol_discharge_number,
       COUNT(*) AS n_discharges
FROM rul_labels
GROUP BY cell_id;
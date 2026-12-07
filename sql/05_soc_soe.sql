/*
 ==============================================================
 State of charge (SoC) and state of energy (SoE)
 Creates the view soc_soe_labels: one row per discharge sample,
 with SoC and SoE calculated by coulomb counting.
   SoC = 1 - charge out so far / this cycle's measured capacity
   SoE = 1 - energy out so far / this cycle's total energy out
 Charge and energy are running sums of current x time step
 (and x voltage for energy), divided by 3600 (seconds to hours).
 Discharge current is negative, so it is negated.
 Run after 04_rul.sql.
 ==============================================================
 */

USE battery_sox;

CREATE OR REPLACE VIEW soc_soe_labels AS
WITH steps AS (
    -- time step between consecutive samples (0 for the first sample)
    SELECT cycle_id, sample_number, time_s, current_a,
           voltage_v, temperature_c,
           COALESCE(time_s - LAG(time_s) OVER
               (PARTITION BY cycle_id ORDER BY sample_number), 0) AS dt_s
    FROM discharge_samples
),
running AS (
    -- charge (Ah) and energy (Wh) removed since the start of the cycle
    SELECT *,
           SUM(-current_a * dt_s) OVER
               (PARTITION BY cycle_id ORDER BY sample_number) / 3600
               AS charge_out_ah,
           SUM(-current_a * voltage_v * dt_s) OVER
               (PARTITION BY cycle_id ORDER BY sample_number) / 3600
               AS energy_out_wh
    FROM steps
)
SELECT r.*, c.cell_id, c.capacity_ah,
       ROUND(1 - r.charge_out_ah / c.capacity_ah, 4) AS soc,
       ROUND(1 - r.energy_out_wh / MAX(r.energy_out_wh) OVER
           (PARTITION BY r.cycle_id), 4) AS soe
FROM running AS r
JOIN cycles AS c ON r.cycle_id = c.cycle_id;

-- Check: SoC and SoE at the end of the first five discharges
SELECT cycle_id, MIN(soc) AS end_soc, MIN(soe) AS end_soe
FROM soc_soe_labels
GROUP BY cycle_id
ORDER BY cycle_id
LIMIT 5;
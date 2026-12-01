/*
 ==============================================================
 Capacity fade and state of health (SOH)
 Creates the view capacity_fade: one row per discharge cycle,
 with the measured capacity and two SOH definitions:
   soh_rated   = capacity / rated capacity (2.0 Ah)
   soh_initial = capacity / the cell's first measured capacity
 Run after 02_load_data.sql.
 ==============================================================
 */

USE battery_sox;

CREATE OR REPLACE VIEW capacity_fade AS
SELECT c.cell_id, c.cycle_id, c.cycle_number, c.capacity_ah,
       ROW_NUMBER() OVER (PARTITION BY c.cell_id ORDER BY c.cycle_number)
           AS discharge_number,
       ROUND(c.capacity_ah / ce.rated_capacity_ah, 4) AS soh_rated,
       ROUND(c.capacity_ah / FIRST_VALUE(c.capacity_ah)
             OVER (PARTITION BY c.cell_id ORDER BY c.cycle_number), 4)
           AS soh_initial
FROM cycles AS c
JOIN cells AS ce ON c.cell_id = ce.cell_id
WHERE c.cycle_type = 'discharge';

-- Check: first five discharge cycles of B0005
SELECT * FROM capacity_fade WHERE cell_id = 'B0005' LIMIT 5;
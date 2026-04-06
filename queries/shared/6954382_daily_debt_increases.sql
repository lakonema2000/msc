-- MSC — Daily Debt Increases (parameterized)
-- Dune query ID: 6954382
-- https://dune.com/queries/6954382
--
-- Parameters (defaults = OBEX):
--   ilk_bytes32:  0x414c4c4f4341544f522d4f4245582d4100000000000000000000000000000000
--   start_date:   2025-11-01

WITH frobs AS (
  SELECT tr.block_date, tr.block_time, tr.tx_hash, tr."from" AS caller,
    CAST(bytearray_to_int256(substr(tr.input, 133, 32)) AS DOUBLE) / 1e18 AS dink,
    CAST(bytearray_to_int256(substr(tr.input, 165, 32)) AS DOUBLE) / 1e18 AS dart
  FROM ethereum.traces tr
  WHERE tr."to" = 0x35D1b3F3D7966A1DFe207aa4514C12a259A0492B
    AND substr(tr.input, 1, 4) = 0x76088703
    AND substr(tr.input, 5, 32) = {{ilk_bytes32}}
    AND tr.success = true
    AND tr.block_date >= DATE '{{start_date}}'
)
SELECT block_date, block_time, tx_hash, caller,
  dart AS debt_change,
  SUM(dart) OVER (ORDER BY block_time, tx_hash) AS cumulative_debt
FROM frobs
ORDER BY block_time, tx_hash
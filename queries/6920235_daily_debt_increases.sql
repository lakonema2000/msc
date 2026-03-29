-- ALLOCATOR-OBEX-A — Daily Debt Increases (frob)
-- Dune query ID: 6920235
-- https://dune.com/queries/6920235
--
-- Tracks all frob calls on the Vat for ilk ALLOCATOR-OBEX-A, showing daily
-- debt minting (dart) via the OBEX ALM proxy. Includes per-tx amounts and
-- running cumulative total.

-- All frob calls to the Vat (0x35D1...0492B) for ilk ALLOCATOR-OBEX-A
-- triggered via the OBEX ALM proxy (0xb6dD...15A2)
--
-- frob(bytes32 ilk, address u, address v, address w, int256 dink, int256 dart)
-- selector: 0x76088703

WITH frobs AS (
  SELECT
    tr.block_date,
    tr.block_time,
    tr.tx_hash,
    tr."from"                                              AS caller,
    CAST(bytearray_to_int256(substr(tr.input, 133, 32)) AS DOUBLE) / 1e18  AS dink,   -- collateral delta (WAD)
    CAST(bytearray_to_int256(substr(tr.input, 165, 32)) AS DOUBLE) / 1e18  AS dart    -- debt delta (WAD)
  FROM ethereum.traces tr
  WHERE tr."to"   = 0x35D1b3F3D7966A1DFe207aa4514C12a259A0492B          -- Vat
    AND substr(tr.input, 1, 4) = 0x76088703                              -- frob
    AND substr(tr.input, 5, 32)
        = 0x414c4c4f4341544f522d4f4245582d4100000000000000000000000000000000  -- ALLOCATOR-OBEX-A
    AND tr.success = true
    AND tr.block_date >= DATE '2025-11-01'
)

SELECT
  block_date,
  block_time,
  tx_hash,
  caller,
  dart                                                     AS debt_change,
  SUM(dart) OVER (ORDER BY block_time, tx_hash)            AS cumulative_debt
FROM frobs
ORDER BY block_time, tx_hash

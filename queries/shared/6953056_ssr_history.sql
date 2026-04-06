-- Sky Savings Rate (SSR) — Onchain Rate Change History
-- Dune query ID: 6953056
-- https://dune.com/queries/6953056
--
-- Reads all file(bytes32("ssr"), uint256) calls on the sUSDS contract
-- to extract per-second rate and APY at each governance change.

SELECT
  tr.block_date,
  tr.block_time,
  tr.tx_hash,
  -- Extract the per-second rate (27-decimal fixed point)
  CAST(bytearray_to_uint256(substr(tr.input, 37, 32)) AS DOUBLE) / 1e27 AS ssr_per_second,
  -- Convert to APY: (rate^seconds_per_year - 1) * 100
  (POWER(CAST(bytearray_to_uint256(substr(tr.input, 37, 32)) AS DOUBLE) / 1e27, 365 * 24 * 3600) - 1) * 100 AS ssr_apy_pct
FROM ethereum.traces tr
WHERE tr."to" = 0xa3931d71877C0E7a3148CB7Eb4463524FEc27fbD
  AND substr(tr.input, 1, 4) = 0x29ae8114
  AND substr(tr.input, 5, 32) = 0x7373720000000000000000000000000000000000000000000000000000000000
  AND tr.success = true
  AND tr.block_date >= DATE '2024-09-01'
ORDER BY tr.block_time
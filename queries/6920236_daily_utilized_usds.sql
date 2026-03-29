-- ALLOCATOR-OBEX-A — Daily Cumulative Debt (net of subproxy balance)
-- Dune query ID: 6920236
-- https://dune.com/queries/6920236
--
-- Cumulative debt minted via frob on ilk ALLOCATOR-OBEX-A, minus USDS balances
-- in subproxy and ALM proxy, minus sUSDS balance in subproxy.
-- "Utilized USDS" shows net deployed debt.

WITH frobs AS (
  SELECT
    tr.block_date,
    CAST(bytearray_to_int256(substr(tr.input, 165, 32)) AS DOUBLE) / 1e18 AS dart
  FROM ethereum.traces tr
  WHERE tr."to"   = 0x35D1b3F3D7966A1DFe207aa4514C12a259A0492B
    AND substr(tr.input, 1, 4) = 0x76088703
    AND substr(tr.input, 5, 32)
        = 0x414c4c4f4341544f522d4f4245582d4100000000000000000000000000000000
    AND tr.success = true
    AND tr.block_date >= DATE '2025-11-01'
),

daily_debt AS (
  SELECT block_date, SUM(dart) AS daily_debt_change
  FROM frobs
  GROUP BY block_date
),

cumulative_debt AS (
  SELECT
    block_date,
    SUM(daily_debt_change) OVER (ORDER BY block_date) AS cum_debt
  FROM daily_debt
),

-- USDS flows for subproxy + ALM proxy
usds_flows AS (
  SELECT
    block_date,
    SUM(CASE WHEN "to"   = 0x8be042581f581E3620e29F213EA8b94afA1C8071 THEN amount ELSE 0 END)
    - SUM(CASE WHEN "from" = 0x8be042581f581E3620e29F213EA8b94afA1C8071 THEN amount ELSE 0 END)
      AS subproxy_usds_net,
    SUM(CASE WHEN "to"   = 0xb6dD7ae22C9922AFEe0642f9Ac13e58633f715A2 THEN amount ELSE 0 END)
    - SUM(CASE WHEN "from" = 0xb6dD7ae22C9922AFEe0642f9Ac13e58633f715A2 THEN amount ELSE 0 END)
      AS alm_proxy_usds_net
  FROM tokens.transfers
  WHERE blockchain = 'ethereum'
    AND contract_address = 0xdC035D45d973E3EC169d2276DDab16f1e407384F
    AND (
      "to"   IN (0x8be042581f581E3620e29F213EA8b94afA1C8071, 0xb6dD7ae22C9922AFEe0642f9Ac13e58633f715A2)
      OR "from" IN (0x8be042581f581E3620e29F213EA8b94afA1C8071, 0xb6dD7ae22C9922AFEe0642f9Ac13e58633f715A2)
    )
    AND block_date >= DATE '2025-11-01'
  GROUP BY block_date
),

cum_usds AS (
  SELECT
    block_date,
    SUM(subproxy_usds_net)  OVER (ORDER BY block_date) AS cum_subproxy_usds,
    SUM(alm_proxy_usds_net) OVER (ORDER BY block_date) AS cum_alm_usds
  FROM usds_flows
),

-- sUSDS flows for subproxy
susds_flows AS (
  SELECT
    block_date,
    SUM(CASE WHEN "to"   = 0x8be042581f581E3620e29F213EA8b94afA1C8071 THEN amount ELSE 0 END)
    - SUM(CASE WHEN "from" = 0x8be042581f581E3620e29F213EA8b94afA1C8071 THEN amount ELSE 0 END)
      AS subproxy_susds_net
  FROM tokens.transfers
  WHERE blockchain = 'ethereum'
    AND contract_address = 0xa3931d71877C0E7a3148CB7Eb4463524FEc27fbD  -- sUSDS
    AND ("to" = 0x8be042581f581E3620e29F213EA8b94afA1C8071
      OR "from" = 0x8be042581f581E3620e29F213EA8b94afA1C8071)
    AND block_date >= DATE '2025-11-01'
  GROUP BY block_date
),

cum_susds AS (
  SELECT
    block_date,
    SUM(subproxy_susds_net) OVER (ORDER BY block_date) AS cum_subproxy_susds
  FROM susds_flows
),

-- Merge all event dates
all_dates AS (
  SELECT block_date FROM cumulative_debt
  UNION
  SELECT block_date FROM cum_usds
  UNION
  SELECT block_date FROM cum_susds
),

joined AS (
  SELECT
    d.block_date,
    cd.cum_debt,
    cu.cum_subproxy_usds,
    cu.cum_alm_usds,
    cs.cum_subproxy_susds
  FROM all_dates d
  LEFT JOIN cumulative_debt cd ON cd.block_date = d.block_date
  LEFT JOIN cum_usds cu        ON cu.block_date = d.block_date
  LEFT JOIN cum_susds cs       ON cs.block_date = d.block_date
),

filled AS (
  SELECT
    block_date,
    MAX(cum_debt)            OVER (ORDER BY block_date) AS cum_debt,
    MAX(cum_subproxy_usds)   OVER (ORDER BY block_date) AS cum_subproxy_usds,
    MAX(cum_alm_usds)        OVER (ORDER BY block_date) AS cum_alm_usds,
    MAX(cum_subproxy_susds)  OVER (ORDER BY block_date) AS cum_subproxy_susds
  FROM joined
)

SELECT
  block_date,
  cum_debt                                                                AS cumulative_debt_dai,
  COALESCE(cum_subproxy_usds, 0)                                          AS subproxy_usds_balance,
  COALESCE(cum_alm_usds, 0)                                               AS alm_proxy_usds_balance,
  COALESCE(cum_subproxy_susds, 0)                                         AS subproxy_susds_balance,
  cum_debt
    - COALESCE(cum_subproxy_usds, 0)
    - COALESCE(cum_alm_usds, 0)
    - COALESCE(cum_subproxy_susds, 0)                                     AS "Utilized USDS",
  (cum_debt
    - COALESCE(cum_subproxy_usds, 0)
    - COALESCE(cum_alm_usds, 0)
    - COALESCE(cum_subproxy_susds, 0)) / 1e6                              AS net_debt_millions
FROM filled
ORDER BY block_date

-- ALLOCATOR-OBEX-A — Monthly PnL (Maple yield vs Sky interest)
-- Dune query ID: 6920324
-- https://dune.com/queries/6920324
--
-- Full monthly PnL for OBEX allocator.
-- Revenue: syrupUSDC yield on Maple + subproxy USDS earning agent rate (SSR + 0.20%)
--          + subproxy sUSDS earning 0.20% APY (flat).
-- Cost: Sky borrowing at SSR + 0.30% APY on utilized USDS.
-- All rates are date-dependent per SP-BEAM SSR changes.
-- Includes "Obex demand" column showing net deployed capital.

WITH frobs AS (
  SELECT tr.block_date,
    CAST(bytearray_to_int256(substr(tr.input, 165, 32)) AS DOUBLE) / 1e18 AS dart
  FROM ethereum.traces tr
  WHERE tr."to" = 0x35D1b3F3D7966A1DFe207aa4514C12a259A0492B
    AND substr(tr.input, 1, 4) = 0x76088703
    AND substr(tr.input, 5, 32)
        = 0x414c4c4f4341544f522d4f4245582d4100000000000000000000000000000000
    AND tr.success = true AND tr.block_date >= DATE '2025-11-01'
),
daily_debt AS (
  SELECT block_date, SUM(dart) AS dd FROM frobs GROUP BY block_date
),
cum_debt AS (
  SELECT block_date, SUM(dd) OVER (ORDER BY block_date) AS cum_debt FROM daily_debt
),

usds_flows AS (
  SELECT block_date,
    SUM(CASE WHEN "to"   = 0x8be042581f581E3620e29F213EA8b94afA1C8071 THEN amount ELSE 0 END)
    - SUM(CASE WHEN "from" = 0x8be042581f581E3620e29F213EA8b94afA1C8071 THEN amount ELSE 0 END) AS sub_net,
    SUM(CASE WHEN "to"   = 0xb6dD7ae22C9922AFEe0642f9Ac13e58633f715A2 THEN amount ELSE 0 END)
    - SUM(CASE WHEN "from" = 0xb6dD7ae22C9922AFEe0642f9Ac13e58633f715A2 THEN amount ELSE 0 END) AS alm_net
  FROM tokens.transfers
  WHERE blockchain = 'ethereum'
    AND contract_address = 0xdC035D45d973E3EC169d2276DDab16f1e407384F
    AND ("to" IN (0x8be042581f581E3620e29F213EA8b94afA1C8071, 0xb6dD7ae22C9922AFEe0642f9Ac13e58633f715A2)
      OR "from" IN (0x8be042581f581E3620e29F213EA8b94afA1C8071, 0xb6dD7ae22C9922AFEe0642f9Ac13e58633f715A2))
    AND block_date >= DATE '2025-11-01'
  GROUP BY block_date
),
cum_usds AS (
  SELECT block_date,
    SUM(sub_net) OVER (ORDER BY block_date) AS cum_sub_usds,
    SUM(alm_net) OVER (ORDER BY block_date) AS cum_alm_usds
  FROM usds_flows
),

susds_flows AS (
  SELECT block_date,
    SUM(CASE WHEN "to" = 0x8be042581f581E3620e29F213EA8b94afA1C8071 THEN amount ELSE 0 END)
    - SUM(CASE WHEN "from" = 0x8be042581f581E3620e29F213EA8b94afA1C8071 THEN amount ELSE 0 END) AS net
  FROM tokens.transfers
  WHERE blockchain = 'ethereum'
    AND contract_address = 0xa3931d71877C0E7a3148CB7Eb4463524FEc27fbD
    AND ("to" = 0x8be042581f581E3620e29F213EA8b94afA1C8071
      OR "from" = 0x8be042581f581E3620e29F213EA8b94afA1C8071)
    AND block_date >= DATE '2025-11-01'
  GROUP BY block_date
),
cum_susds AS (
  SELECT block_date, SUM(net) OVER (ORDER BY block_date) AS cum_susds FROM susds_flows
),

syrup_flows AS (
  SELECT block_date,
    SUM(CASE WHEN "to" = 0xb6dD7ae22C9922AFEe0642f9Ac13e58633f715A2 THEN amount ELSE 0 END)
    - SUM(CASE WHEN "from" = 0xb6dD7ae22C9922AFEe0642f9Ac13e58633f715A2 THEN amount ELSE 0 END) AS net
  FROM tokens.transfers
  WHERE blockchain = 'ethereum'
    AND contract_address = 0x80ac24aa929eaf5013f6436cda2a7ba190f5cc0b
    AND ("to" = 0xb6dD7ae22C9922AFEe0642f9Ac13e58633f715A2
      OR "from" = 0xb6dD7ae22C9922AFEe0642f9Ac13e58633f715A2)
    AND block_date >= DATE '2025-11-01'
  GROUP BY block_date
),
cum_syrup AS (
  SELECT block_date, SUM(net) OVER (ORDER BY block_date) AS cum_syrup FROM syrup_flows
),

usdc_deposits AS (
  SELECT block_date, SUM(amount) AS dep
  FROM tokens.transfers
  WHERE blockchain = 'ethereum'
    AND contract_address = 0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48
    AND "from" = 0xb6dD7ae22C9922AFEe0642f9Ac13e58633f715A2
    AND "to"   = 0x80ac24aa929eaf5013f6436cda2a7ba190f5cc0b
    AND block_date >= DATE '2025-11-01'
  GROUP BY block_date
),
cum_cost AS (
  SELECT block_date, SUM(dep) OVER (ORDER BY block_date) AS cum_usdc FROM usdc_deposits
),

calendar AS (
  SELECT d AS block_date
  FROM UNNEST(SEQUENCE(DATE '2025-11-17', CURRENT_DATE, INTERVAL '1' DAY)) AS t(d)
),
prices AS (
  SELECT CAST(timestamp AS DATE) AS block_date, price
  FROM prices.day
  WHERE blockchain = 'ethereum'
    AND contract_address = 0x80ac24aa929eaf5013f6436cda2a7ba190f5cc0b
    AND timestamp >= CAST('2025-11-01' AS TIMESTAMP)
),

joined AS (
  SELECT c.block_date,
    cd.cum_debt, cu.cum_sub_usds, cu.cum_alm_usds, cs.cum_susds,
    sy.cum_syrup, cc.cum_usdc, p.price
  FROM calendar c
  LEFT JOIN cum_debt cd   ON cd.block_date = c.block_date
  LEFT JOIN cum_usds cu   ON cu.block_date = c.block_date
  LEFT JOIN cum_susds cs  ON cs.block_date = c.block_date
  LEFT JOIN cum_syrup sy  ON sy.block_date = c.block_date
  LEFT JOIN cum_cost cc   ON cc.block_date = c.block_date
  LEFT JOIN prices p      ON p.block_date  = c.block_date
),

filled AS (
  SELECT block_date,
    MAX(cum_debt)      OVER (ORDER BY block_date) AS cum_debt,
    MAX(cum_sub_usds)  OVER (ORDER BY block_date) AS cum_sub_usds,
    MAX(cum_alm_usds)  OVER (ORDER BY block_date) AS cum_alm_usds,
    MAX(cum_susds)     OVER (ORDER BY block_date) AS cum_susds,
    MAX(cum_syrup)     OVER (ORDER BY block_date) AS cum_syrup,
    MAX(cum_usdc)      OVER (ORDER BY block_date) AS cum_usdc,
    MAX(price)         OVER (ORDER BY block_date) AS price
  FROM joined
),

daily AS (
  SELECT
    block_date,
    -- Obex demand = debt minus all idle (subproxy USDS + ALM USDS + subproxy sUSDS)
    COALESCE(cum_debt,0) - COALESCE(cum_sub_usds,0)
      - COALESCE(cum_alm_usds,0) - COALESCE(cum_susds,0)      AS obex_demand,
    -- Idle subproxy balances
    COALESCE(cum_sub_usds,0)                                    AS sub_usds,
    COALESCE(cum_susds,0)                                       AS sub_susds,
    -- Interest cost @ borrow rate (SSR + 0.30%) APY on obex demand
    (COALESCE(cum_debt,0) - COALESCE(cum_sub_usds,0)
      - COALESCE(cum_alm_usds,0) - COALESCE(cum_susds,0))
      * (POWER(CASE
          WHEN block_date < DATE '2025-11-07' THEN 1.048   -- SSR 4.50% + 0.30%
          WHEN block_date < DATE '2025-11-11' THEN 1.0455  -- SSR 4.25% + 0.30%
          WHEN block_date < DATE '2025-12-02' THEN 1.048   -- SSR 4.50% + 0.30%
          WHEN block_date < DATE '2025-12-16' THEN 1.0455  -- SSR 4.25% + 0.30%
          WHEN block_date < DATE '2026-03-09' THEN 1.043   -- SSR 4.00% + 0.30%
          ELSE 1.0405                                       -- SSR 3.75% + 0.30%
        END, 1.0/365) - 1)                                     AS int_cost,
    -- Agent rate earnings: USDS @ SSR + 0.20% APY, sUSDS @ 0.20% APY
    COALESCE(cum_sub_usds,0)
      * (POWER(CASE
          WHEN block_date < DATE '2025-11-07' THEN 1.047   -- SSR 4.50% + 0.20%
          WHEN block_date < DATE '2025-11-11' THEN 1.0445  -- SSR 4.25% + 0.20%
          WHEN block_date < DATE '2025-12-02' THEN 1.047   -- SSR 4.50% + 0.20%
          WHEN block_date < DATE '2025-12-16' THEN 1.0445  -- SSR 4.25% + 0.20%
          WHEN block_date < DATE '2026-03-09' THEN 1.042   -- SSR 4.00% + 0.20%
          ELSE 1.0395                                       -- SSR 3.75% + 0.20%
        END, 1.0/365) - 1)
      + COALESCE(cum_susds,0) * (POWER(1.002, 1.0/365) - 1)    AS supply_earnings,
    -- Position
    COALESCE(cum_syrup,0) * COALESCE(price,0)                   AS pos_value,
    COALESCE(cum_usdc,0)                                        AS cost_basis,
    COALESCE(cum_syrup,0) * COALESCE(price,0)
      - COALESCE(cum_usdc,0)                                    AS unrealized_gain
  FROM filled
  WHERE COALESCE(cum_debt,0) > 0
),

monthly_bounds AS (
  SELECT
    DATE_TRUNC('month', block_date) AS month,
    LAST_VALUE(unrealized_gain) OVER (
      PARTITION BY DATE_TRUNC('month', block_date)
      ORDER BY block_date
      ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING
    ) AS ug_end,
    FIRST_VALUE(unrealized_gain) OVER (
      PARTITION BY DATE_TRUNC('month', block_date)
      ORDER BY block_date
      ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING
    ) AS ug_start,
    int_cost,
    supply_earnings,
    pos_value,
    cost_basis,
    unrealized_gain,
    obex_demand,
    sub_usds,
    sub_susds,
    block_date
  FROM daily
)

SELECT
  month,
  COUNT(*)                                                AS days,
  MAX(cost_basis)                                         AS usdc_deposited,
  MAX(pos_value)                                          AS position_value_eom,
  MAX(unrealized_gain)                                    AS unrealized_gain_eom,
  -- Obex demand (end of month)
  MAX(obex_demand)                                        AS "Obex demand",
  -- Revenue
  MAX(ug_end) - MAX(ug_start)                             AS maple_yield,
  SUM(supply_earnings)                                    AS subproxy_supply_earnings,
  (MAX(ug_end) - MAX(ug_start)) + SUM(supply_earnings)   AS total_revenue,
  -- Cost
  SUM(int_cost)                                           AS total_interest,
  -- PnL
  (MAX(ug_end) - MAX(ug_start))
    + SUM(supply_earnings)
    - SUM(int_cost)                                       AS monthly_pnl,
  -- Cumulative PnL
  SUM(
    (MAX(ug_end) - MAX(ug_start))
    + SUM(supply_earnings)
    - SUM(int_cost)
  ) OVER (ORDER BY month)                                 AS cumulative_pnl
FROM monthly_bounds
GROUP BY month
ORDER BY month

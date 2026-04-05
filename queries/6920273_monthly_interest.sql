-- ALLOCATOR-OBEX-A — Monthly Interest Owed
-- Dune query ID: 6920273
-- https://dune.com/queries/6920273
--
-- Monthly interest owed by OBEX agent to Sky.
-- Utilized USDS charged at borrow rate (SSR + 0.30%) APY, date-dependent per SP-BEAM changes.
-- sUSDS held in subproxy charged at 0.55% APY
-- (net spread only, since sUSDS earns SSR).
-- Per-second compounding via daily interest = D * [(1+APY)^(1/365) - 1].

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

susds_flows AS (
  SELECT
    block_date,
    SUM(CASE WHEN "to"   = 0x8be042581f581E3620e29F213EA8b94afA1C8071 THEN amount ELSE 0 END)
    - SUM(CASE WHEN "from" = 0x8be042581f581E3620e29F213EA8b94afA1C8071 THEN amount ELSE 0 END)
      AS subproxy_susds_net
  FROM tokens.transfers
  WHERE blockchain = 'ethereum'
    AND contract_address = 0xa3931d71877C0E7a3148CB7Eb4463524FEc27fbD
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

event_dates AS (
  SELECT block_date, cum_debt, NULL AS cum_subproxy_usds, NULL AS cum_alm_usds, NULL AS cum_susds
  FROM cumulative_debt
  UNION ALL
  SELECT block_date, NULL, cum_subproxy_usds, cum_alm_usds, NULL FROM cum_usds
  UNION ALL
  SELECT block_date, NULL, NULL, NULL, cum_subproxy_susds FROM cum_susds
),

merged AS (
  SELECT
    block_date,
    MAX(cum_debt)           AS cum_debt,
    MAX(cum_subproxy_usds)  AS cum_subproxy_usds,
    MAX(cum_alm_usds)       AS cum_alm_usds,
    MAX(cum_susds)          AS cum_susds
  FROM event_dates
  GROUP BY block_date
),

calendar AS (
  SELECT d AS block_date
  FROM UNNEST(SEQUENCE(DATE '2025-11-17', CURRENT_DATE, INTERVAL '1' DAY)) AS t(d)
),

cal_joined AS (
  SELECT c.block_date, m.cum_debt, m.cum_subproxy_usds, m.cum_alm_usds, m.cum_susds
  FROM calendar c
  LEFT JOIN merged m ON m.block_date = c.block_date
),

filled AS (
  SELECT
    block_date,
    MAX(cum_debt)           OVER (ORDER BY block_date) AS cum_debt,
    MAX(cum_subproxy_usds)  OVER (ORDER BY block_date) AS cum_subproxy_usds,
    MAX(cum_alm_usds)       OVER (ORDER BY block_date) AS cum_alm_usds,
    MAX(cum_susds)          OVER (ORDER BY block_date) AS cum_susds
  FROM cal_joined
),

daily AS (
  SELECT
    block_date,
    COALESCE(cum_debt, 0)
      - COALESCE(cum_subproxy_usds, 0)
      - COALESCE(cum_alm_usds, 0)
      - COALESCE(cum_susds, 0)                                    AS utilized_usds,
    COALESCE(cum_susds, 0)                                        AS susds_balance,
    -- Interest on utilized portion @ borrow rate (SSR + 0.30%) APY
    (COALESCE(cum_debt, 0)
      - COALESCE(cum_subproxy_usds, 0)
      - COALESCE(cum_alm_usds, 0)
      - COALESCE(cum_susds, 0))
      * (POWER(CASE
          WHEN block_date < DATE '2025-11-07' THEN 1.048   -- SSR 4.50% + 0.30%
          WHEN block_date < DATE '2025-11-11' THEN 1.0455  -- SSR 4.25% + 0.30%
          WHEN block_date < DATE '2025-12-02' THEN 1.048   -- SSR 4.50% + 0.30%
          WHEN block_date < DATE '2025-12-16' THEN 1.0455  -- SSR 4.25% + 0.30%
          WHEN block_date < DATE '2026-03-09' THEN 1.043   -- SSR 4.00% + 0.30%
          ELSE 1.0405                                       -- SSR 3.75% + 0.30%
        END, 1.0 / 365) - 1)                                     AS interest_utilized,
    -- Interest on sUSDS portion @ 0.55% APY (spread only)
    COALESCE(cum_susds, 0)
      * (POWER(1.0055, 1.0 / 365) - 1)                           AS interest_susds
  FROM filled
  WHERE COALESCE(cum_debt, 0) > 0
)

SELECT
  DATE_TRUNC('month', block_date)                                  AS month,
  COUNT(*)                                                         AS days_in_period,
  AVG(utilized_usds)                                               AS avg_utilized_usds,
  AVG(susds_balance)                                               AS avg_susds_balance,
  SUM(interest_utilized)                                           AS interest_on_utilized,
  SUM(interest_susds)                                              AS interest_on_susds,
  SUM(interest_utilized) + SUM(interest_susds)                     AS total_monthly_interest,
  (SUM(interest_utilized) + SUM(interest_susds)) / 1e3             AS total_interest_k,
  SUM(SUM(interest_utilized) + SUM(interest_susds))
    OVER (ORDER BY DATE_TRUNC('month', block_date))                AS cumulative_interest
FROM daily
GROUP BY DATE_TRUNC('month', block_date)
ORDER BY month

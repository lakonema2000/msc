-- MSC — Subproxy Daily USDS Balance (parameterized)
-- Dune query ID: 6954383
-- https://dune.com/queries/6954383
--
-- Parameters (defaults = OBEX):
--   subproxy_address:    0x8be042581f581E3620e29F213EA8b94afA1C8071
--   start_date:          2025-11-01
--   calendar_start_date: 2025-11-17

WITH usds_flows AS (
  SELECT block_date,
    SUM(CASE WHEN "to" = {{subproxy_address}} THEN amount ELSE 0 END)
    - SUM(CASE WHEN "from" = {{subproxy_address}} THEN amount ELSE 0 END) AS daily_net
  FROM tokens.transfers
  WHERE blockchain = 'ethereum'
    AND contract_address = 0xdC035D45d973E3EC169d2276DDab16f1e407384F
    AND ("to" = {{subproxy_address}} OR "from" = {{subproxy_address}})
    AND block_date >= DATE '{{start_date}}'
  GROUP BY block_date
),
cum AS (
  SELECT block_date, daily_net,
    SUM(daily_net) OVER (ORDER BY block_date) AS cum_usds_balance
  FROM usds_flows
),
calendar AS (
  SELECT d AS block_date
  FROM UNNEST(SEQUENCE(DATE '{{calendar_start_date}}', CURRENT_DATE, INTERVAL '1' DAY)) AS t(d)
),
joined AS (
  SELECT c.block_date, cu.daily_net, cu.cum_usds_balance
  FROM calendar c LEFT JOIN cum cu ON cu.block_date = c.block_date
)
SELECT block_date, daily_net,
  MAX(cum_usds_balance) OVER (ORDER BY block_date) AS usds_balance
FROM joined
ORDER BY block_date
# OBEX Allocator — Sky Ecosystem Analysis

> **Note:** Queries use date-dependent rates that track all SSR changes via SP-BEAM governance. Borrow rate = SSR + 0.30%, agent rate (supply) = SSR + 0.20%. See [RULES.md](RULES.md) for the full SSR history and calculation rules.

## Overview

OBEX is a prime agent in the Sky ecosystem (formerly MakerDAO) that mints USDS debt via the allocator framework and deploys it into Maple Finance's syrupUSDC product.

## Architecture

![MSC diagram](msc_diagram.png)

The diagram shows the Allocation Module (closed system — funds can't be withdrawn using standard functions), with the Vat minting debt for ilk `ALLOCATOR-OBEX-A`. The MSC process mints new debt at the Vat and distributes gains to the Prime Agent (SubProxy) and Sky (Surplus Buffer). The SubProxy acts as the treasury account where gains are stored after MSC.

## Key contracts

| Contract | Address | Role |
|----------|---------|------|
| Vat | `0x35D1b3F3D7966A1DFe207aa4514C12a259A0492B` | Source of truth for debt (frob / ilk art) |
| ALM Proxy | `0xb6dD7ae22C9922AFEe0642f9Ac13e58633f715A2` | Holds syrupUSDC position, routes USDS/USDC |
| Subproxy | `0x8be042581f581E3620e29F213EA8b94afA1C8071` | Holds idle USDS (earns supply rate) |
| syrupUSDC (Maple) | `0x80ac24aa929eaf5013f6436cda2a7ba190f5cc0b` | Yield-bearing vault token |
| USDS | `0xdC035D45d973E3EC169d2276DDab16f1e407384F` | Stablecoin (debt denomination) |
| sUSDS | `0xa3931d71877C0E7a3148CB7Eb4463524FEc27fbD` | Savings token (not currently held) |
| USDC | `0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48` | Intermediate token for Maple deposits |

## Ilk

- **Name:** `ALLOCATOR-OBEX-A`
- **bytes32:** `0x414c4c4f4341544f522d4f4245582d4100000000000000000000000000000000`
- **Auto Line config:** 2.5B ceiling, 50M gap, 86,400s TTL

## Governance spell (Nov 17 2025)

Transaction: [`0x865f7bbd...`](https://etherscan.io/tx/0x865f7bbd3976013411cb77c68822b362f50ea114c798257c1a041352e6ffc518)

This spell initialized the ALLOCATOR-OBEX-A ilk and configured the Auto Line. It also minted 21M USDS via `suck` (unbacked system debt through the Vow), **not** via `frob` against the ilk. The 21M USDS landed in the subproxy and has remained there since.

## Debt minting flow

Proper ilk-based debt minting started the day after the spell (Nov 18 2025) via `frob` calls:

1. AllocatorVault calls `frob` on the Vat for ilk ALLOCATOR-OBEX-A (dart > 0, dink = 0)
2. Internal DAI is created, converted to USDS
3. USDS flows to the ALM proxy
4. ALM proxy converts USDS -> DAI -> PSM -> USDC
5. ALM proxy deposits USDC into Maple syrupUSDC vault, receiving syrupUSDC tokens

By Jan 6 2026, 600M cumulative debt was minted across 25 frob transactions (typically 20-50M per day, respecting the Auto Line gap/TTL).

## Idle balances

- **Subproxy** holds ~21M USDS (from the initial `suck` mint). No sUSDS has ever been held.
- **ALM proxy** USDS balance is always 0 — it passes through immediately.
- The ALM proxy holds ~525.7M syrupUSDC (from 600M USDC deposited).

## Rates

| Rate | Value | Description |
|------|-------|-------------|
| SSR (Sky Savings Rate) | Variable | Base rate, set via SP-BEAM governance (see [RULES.md](RULES.md)) |
| Borrow rate | **SSR + 0.30% APY** | Cost of minting USDS debt |
| Agent rate (supply) | **SSR + 0.20% APY** | Earned on idle USDS in subproxy |
| sUSDS flat rate | **0.20% APY** | Earned on sUSDS in subproxy (not SSR-based) |

All rates are APY with **per-second compounding**.

## Accounting rules

| Contract | Balance | Sign | Rate | PnL bucket | Comment |
|----------|---------|------|------|------------|---------|
| Vat | Cumulative `frob` debt (ilk `art`) | - | 4.30% APY (borrow) | Cost | Interests to be paid to Sky |
| Subproxy | USDS balance | + | 4.20% APY (supply) | Revenue | Agent Rate (SSR + 0.2%) |
| Subproxy | sUSDS balance | + | 0.20% APY | Revenue | Flat agent rate (not SSR-based) |
| ALM Proxy | USDS balance | Nets to 0 | N/A | — | Should not pay debt (unutilized USDS) |
| ALM Proxy | syrupUSDC balance × price | + | Mark-to-market | Revenue | Allocation tokens |
| ALM Proxy | USDC deposited into Maple | - | N/A (cost basis) | — | |
| syrupUSDC | Position value - cost basis | + | Implicit (Maple yield) | Revenue | |

**How to read:**
- **Sign (+):** reduces net debt / generates revenue
- **Sign (-):** increases net debt / generates cost
- **Obex demand** = Vat debt (-) + Subproxy USDS (+) + Subproxy sUSDS (+) + ALM Proxy USDS (+). This is the base for the 4.30% interest cost.
- **Monthly PnL** = syrupUSDC yield + subproxy supply earnings - interest on Obex demand

## Interest calculation

The APY already accounts for compounding. For any debt `D` over `d` days:

```
Interest = D * [(1 + APY)^(d / 365) - 1]
```

Daily interest is computed as:

```
daily_interest = D * [(1 + APY)^(1/365) - 1]
```

Dividing APY by 12 (APR approach) is incorrect — it overstates monthly cost by ignoring that compounding is already embedded in the APY.

## PnL framework

**Revenue:**
- Maple yield: mark-to-market change in syrupUSDC position value minus cost basis (USDC deposited)
- Supply rate earnings: subproxy USDS balance * 4.20% APY daily rate + subproxy sUSDS balance * 0.20% APY daily rate

**Cost:**
- Sky interest: "Obex demand" (utilized USDS = total debt - subproxy USDS - subproxy sUSDS - ALM proxy USDS) * 4.30% APY daily rate
- Subproxy USDS does **not** pay the borrow rate — it earns the supply rate instead

**"Obex demand"** = net capital actually deployed = cumulative frob debt - idle subproxy balances

**Monthly PnL** = total revenue (maple yield + supply earnings) - total interest cost

## Dune queries

| Query | ID | Local file | Description |
|-------|----|------------|-------------|
| Daily frob history | [6920235](https://dune.com/queries/6920235) | [`queries/6920235_daily_debt_increases.sql`](queries/6920235_daily_debt_increases.sql) | Per-tx debt minting detail with cumulative totals |
| Daily utilized USDS | [6920236](https://dune.com/queries/6920236) | [`queries/6920236_daily_utilized_usds.sql`](queries/6920236_daily_utilized_usds.sql) | Cumulative debt minus idle balances, "Utilized USDS" |
| Monthly interest | [6920273](https://dune.com/queries/6920273) | [`queries/6920273_monthly_interest.sql`](queries/6920273_monthly_interest.sql) | Monthly interest owed at 4.30% APY |
| Monthly PnL | [6920324](https://dune.com/queries/6920324) | [`queries/6920324_monthly_pnl.sql`](queries/6920324_monthly_pnl.sql) | Full PnL: Maple yield + supply earnings - interest |
| SSR history | [6953056](https://dune.com/queries/6953056) | [`queries/6953056_ssr_history.sql`](queries/6953056_ssr_history.sql) | Onchain SSR rate changes from sUSDS contract |
| Subproxy USDS balance | [6953103](https://dune.com/queries/6953103) | [`queries/6953103_subproxy_usds_balance.sql`](queries/6953103_subproxy_usds_balance.sql) | Daily USDS balance in Obex subproxy |

## PnL summary (as of Apr 6 2026)

| Month | Obex Demand | Maple Yield | Supply Earnings | Interest Cost | Monthly PnL | Cumul. PnL |
|-------|------------|-------------|-----------------|---------------|-------------|------------|
| Nov 25 (13d) | 149M | 264K | 34K | 174K | +124K | +124K |
| Dec 25 | 449M | 1,541K | 76K | 1,200K | +416K | +540K |
| Jan 26 | 579M | 2,464K | 73K | 2,030K | +507K | +1,047K |
| Feb 26 | 579M | 1,849K | 68K | 1,869K | +48K | +1,095K |
| Mar 26 | 579M | 1,971K | 72K | 1,981K | +61K | +1,157K |
| Apr 26 (5d) | 578M | 465K | 11K | 315K | +162K | +1,319K |

Cumulative PnL: **~+1.32M USDS**. The strategy was most profitable during the ramp-up phase (Nov-Jan). Feb-Mar margins compressed as Maple yield converged toward the borrow rate. Rates are date-dependent per SP-BEAM SSR changes — see [RULES.md](RULES.md) for the full history.

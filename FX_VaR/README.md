# FX VaR

5-day 95% VaR for an FX portfolio, as of 21 December 2026. USD millions.

| Measure | 5D 95% VaR |
|---|---|
| **Simple sum of every currency (no diversification)** | **1.285** |
| Total with diversification | 0.733 |

Positions and per-currency figures are left out on purpose.

## Method

- Historical simulation: 515 overlapping 5-day returns, 20 December 2024 to 21 December 2026.
- One position's VaR was supplied separately. The diversified total treats it as uncorrelated with the rest; the simple sum adds it in full.
- Spot only. Carry, forward points and options are excluded.
- Rates are free daily mid rates from [currency-api](https://github.com/fawazahmed0/exchange-api), not checked against a terminal.
- VaR says nothing about how large losses beyond the 95% level could be. Managed currencies can gap much further than this window shows.

## Files

| File | Purpose |
|---|---|
| `fetch_rates.ps1` | Downloads daily USD rates to `fxdata/usd_rates_em.csv` |
| `fx_var.ps1` | Historical, parametric and EWMA VaR, expected shortfall and contributions |
| `fxdata/usd_rates_em.csv` | Weekday rates, units of currency per 1 USD, from March 2024 |

## Usage

Positions are passed on the command line in USD millions. `+` means long the currency and short USD. The positions below are made up.

```powershell
.\fetch_rates.ps1 -End 2026-12-21
.\fx_var.ps1 -Positions 'eur=10,mxn=-5' -Start 2024-12-20 -End 2026-12-21
```

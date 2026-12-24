# TrendAlign bot (MT5)

**What it does:** once an hour, right when a new 1-hour candle starts, it looks at the last *finished* 1-Day, 4-Hour and 1-Hour candles.

- **All three went up:** it opens a **buy**.
- **All three went down:** it opens a **sell**.
- **Mixed:** it does nothing.

The "last 1-Day candle" means **yesterday's** finished daily candle, not today's, which is still forming.

> ⚠️ **No bot is guaranteed to make money.** Test this on a **demo account** first, for weeks, before using real money.

---

## How each trade is set up

| Setting | Default | What it means |
|---|---|---|
| `RiskPercent` | 1.0 | If the stop loss is hit you lose about 1% of your balance. The bot picks the lot size for you. |
| `RewardRatio` | 2.0 | Take profit is 2× the stop distance (1:2). |
| `StopATRMultiplier` | 1.5 | Stop loss = 1.5 × the average size of recent 1-hour candles, so it adapts to each pair. |
| `MaxDailyLossPercent` | 3.0 | After the bot loses 3% in a day (across all pairs), it stops opening trades until tomorrow. |
| `MaxTradesPerDay` | 2 | Max new trades per pair per day. |
| `UseBreakEven` | on | Once a trade is up 1× its risk, the stop moves to the entry price. |
| `UseTrendFilter` | off | Optional extra check: price must also be above (buys) or below (sells) the 50-day average. |

It opens only one trade per pair at a time.

---

## Step 1: Put it in MT5

1. In MT5 click **File → Open Data Folder**.
2. Open the **MQL5** folder, then **Experts**.
3. Copy `TrendAlign_EA.mq5` into that folder.
4. Back in MT5, press **F4** to open MetaEditor. Find the file under *Experts* on the left and double-click it.
5. Press **F7** (Compile). At the bottom you should see **0 errors**.
   - If you see errors, copy the red lines and send them to Claude. The code hasn't been compiled yet, so a small fix may be needed.
6. Close MetaEditor. In MT5's **Navigator** panel (Ctrl+N), right-click **Expert Advisors → Refresh**. You'll see **TrendAlign_EA**.

## Step 2: Backtest (test on past prices, no money involved)

1. Press **Ctrl+R** to open the **Strategy Tester**.
2. **Expert:** TrendAlign_EA. **Symbol:** e.g. EURUSD. **Timeframe:** H1.
3. **Date:** the last 2–3 years. **Modelling:** "Every tick based on real ticks" (or "1 minute OHLC" for speed).
4. Click **Start**. When it finishes, look at the **Backtest** and **Graph** tabs:
   - **Total Net Profit:** did it make or lose money?
   - **Balance graph:** a steady climb is good; a sawtooth going down is bad.
   - **Maximal drawdown:** the biggest drop from a peak. Lower is better.
5. Repeat for each pair you trade. Send the results to Claude and we'll review them together.

## Step 3: Demo account (fake money, live market)

1. Log in to a **demo** account.
2. Open a chart for each pair (any timeframe is fine, but H1 is easiest to watch).
3. Drag **TrendAlign_EA** onto each chart. On the **Common** tab, tick **Allow Algo Trading**. Click OK.
4. Make sure the **Algo Trading** button at the top of MT5 is **green**.
5. The top-left of each chart shows the bot's status: the candle directions, today's P/L and what it did last.
6. Leave it running. The bot only works while MT5 is open and connected.

Only consider real money after several weeks on demo, starting small.

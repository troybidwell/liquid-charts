//+------------------------------------------------------------------+
//|                                               TrendAlign_EA.mq5 |
//|                                                                  |
//|  YOUR RULE, AS CODE:                                             |
//|    If the last finished 1-Day, 4-Hour and 1-Hour candles all     |
//|    point the same way, open a trade in that direction.           |
//|      - all three green (closed higher than they opened) -> BUY   |
//|      - all three red   (closed lower  than they opened) -> SELL  |
//|                                                                  |
//|  The bot checks once per hour, right when a new 1-hour candle    |
//|  starts. Put it on the chart of every pair you want it to watch. |
//|                                                                  |
//|  Safety built in: fixed % risk per trade, daily loss limit,      |
//|  max trades per day, one trade per pair at a time, spread check, |
//|  optional break-even.                                            |
//+------------------------------------------------------------------+
#property version     "1.00"
#property description "Buys when the last 1D, 4H and 1H candles are all up; sells when all are down."
#property description "Risks a fixed % per trade, with a daily loss limit. TEST ON A DEMO ACCOUNT FIRST."

#include <Trade\Trade.mqh>

//====================================================================
input group "Entry rule (which candles must agree)"
input bool   UseD1          = true;    // Last 1-Day candle must agree
input bool   UseH4          = true;    // Last 4-Hour candle must agree
input bool   UseH1          = true;    // Last 1-Hour candle must agree
input bool   UseTrendFilter = false;   // Extra filter: price also on the right side of a daily moving average
input int    TrendMAPeriod  = 50;      // Daily moving average length (for the extra filter)

input group "Risk (how much you can lose per trade)"
input double RiskPercent       = 1.0;  // % of account balance risked per trade
input double RewardRatio       = 2.0;  // Take profit = this many times the risk (2 = 1:2)
input double StopATRMultiplier = 1.5;  // Stop loss distance = this x the average 1-hour candle size (ATR)
input int    ATRPeriod         = 14;   // How many 1-hour candles to average for the ATR

input group "Safety limits"
input double MaxDailyLossPercent = 3.0;  // Stop trading for the day after losing this % (0 = off)
input int    MaxTradesPerDay     = 2;    // Max new trades per pair per day (0 = no limit)
input double MaxSpreadOfStop     = 0.20; // Skip if the spread is bigger than this part of the stop (0.20 = 20%)
input bool   UseBreakEven        = true; // Move stop loss to entry once the trade is in profit
input double BreakEvenAtR        = 1.0;  // ...when profit reaches this many times the risk

input group "Other"
input bool   AllowBuys   = true;       // Allow buy trades
input bool   AllowSells  = true;       // Allow sell trades
input ulong  MagicNumber = 20261224;   // ID number for this bot's trades (leave as is)
//====================================================================

CTrade   g_trade;
int      g_atrHandle = INVALID_HANDLE;
int      g_maHandle  = INVALID_HANDLE;
datetime g_lastBar   = 0;
string   g_lastMsg   = "Waiting for the next 1-hour candle...";

//+------------------------------------------------------------------+
int OnInit()
  {
   if(RiskPercent <= 0.0 || RiskPercent > 10.0)
     { Alert("TrendAlign: RiskPercent must be between 0 and 10."); return(INIT_PARAMETERS_INCORRECT); }
   if(RewardRatio <= 0.0 || StopATRMultiplier <= 0.0 || ATRPeriod < 1)
     { Alert("TrendAlign: RewardRatio, StopATRMultiplier and ATRPeriod must be above 0."); return(INIT_PARAMETERS_INCORRECT); }
   if(!UseD1 && !UseH4 && !UseH1)
     { Alert("TrendAlign: turn on at least one of UseD1, UseH4, UseH1."); return(INIT_PARAMETERS_INCORRECT); }

   g_atrHandle = iATR(_Symbol, PERIOD_H1, ATRPeriod);
   if(g_atrHandle == INVALID_HANDLE)
     { Alert("TrendAlign: could not create the ATR indicator."); return(INIT_FAILED); }

   if(UseTrendFilter)
     {
      g_maHandle = iMA(_Symbol, PERIOD_D1, TrendMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
      if(g_maHandle == INVALID_HANDLE)
        { Alert("TrendAlign: could not create the moving average."); return(INIT_FAILED); }
     }

   g_trade.SetExpertMagicNumber(MagicNumber);
   g_trade.SetDeviationInPoints(20);
   g_trade.SetTypeFillingBySymbol(_Symbol);

   // Don't trade instantly on the bar we were attached in; wait for a fresh 1-hour candle.
   g_lastBar = iTime(_Symbol, PERIOD_H1, 0);
   UpdatePanel();
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   if(g_atrHandle != INVALID_HANDLE) IndicatorRelease(g_atrHandle);
   if(g_maHandle  != INVALID_HANDLE) IndicatorRelease(g_maHandle);
   Comment("");
  }

//+------------------------------------------------------------------+
void OnTick()
  {
   if(UseBreakEven) ManageBreakEven();

   datetime barTime = iTime(_Symbol, PERIOD_H1, 0);
   if(barTime != 0 && barTime != g_lastBar)
     {
      g_lastBar = barTime;
      TryEntry();
     }
   UpdatePanel();
  }

//+------------------------------------------------------------------+
//| +1 = last finished candle was up, -1 = down, 0 = flat/no data   |
//+------------------------------------------------------------------+
int CandleDir(ENUM_TIMEFRAMES tf)
  {
   double o = iOpen(_Symbol, tf, 1);
   double c = iClose(_Symbol, tf, 1);
   if(o <= 0.0 || c <= 0.0) return(0);
   if(c > o) return(1);
   if(c < o) return(-1);
   return(0);
  }

string DirText(int d) { return(d > 0 ? "UP" : (d < 0 ? "DOWN" : "flat")); }

//+------------------------------------------------------------------+
//| +1 = buy signal, -1 = sell signal, 0 = no trade                 |
//+------------------------------------------------------------------+
int Signal()
  {
   int dir = 0;
   ENUM_TIMEFRAMES tfs[3] = {PERIOD_D1, PERIOD_H4, PERIOD_H1};
   bool            use[3];
   use[0] = UseD1; use[1] = UseH4; use[2] = UseH1;

   for(int i = 0; i < 3; i++)
     {
      if(!use[i]) continue;
      int d = CandleDir(tfs[i]);
      if(d == 0) return(0);
      if(dir == 0) dir = d;
      else if(d != dir) return(0);
     }

   if(dir != 0 && UseTrendFilter)
     {
      double ma[1];
      if(CopyBuffer(g_maHandle, 0, 1, 1, ma) != 1) return(0);
      double price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(dir > 0 && price <= ma[0]) return(0);
      if(dir < 0 && price >= ma[0]) return(0);
     }

   if(dir > 0 && !AllowBuys)  return(0);
   if(dir < 0 && !AllowSells) return(0);
   return(dir);
  }

//+------------------------------------------------------------------+
bool HasOpenPosition()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC) == MagicNumber)
         return(true);
     }
   return(false);
  }

datetime DayStart() { return(iTime(_Symbol, PERIOD_D1, 0)); }

// New trades this bot opened on this pair today
int TradesToday()
  {
   if(!HistorySelect(DayStart(), TimeCurrent() + 60)) return(0);
   int count = 0;
   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
     {
      ulong deal = HistoryDealGetTicket(i);
      if(deal == 0) continue;
      if((ulong)HistoryDealGetInteger(deal, DEAL_MAGIC) != MagicNumber) continue;
      if(HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol) continue;
      if(HistoryDealGetInteger(deal, DEAL_ENTRY) == DEAL_ENTRY_IN) count++;
     }
   return(count);
  }

// Today's profit/loss for this bot on ALL pairs (closed trades + open trades)
double TodayPL()
  {
   double pl = 0.0;
   if(HistorySelect(DayStart(), TimeCurrent() + 60))
     {
      for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
        {
         ulong deal = HistoryDealGetTicket(i);
         if(deal == 0) continue;
         if((ulong)HistoryDealGetInteger(deal, DEAL_MAGIC) != MagicNumber) continue;
         long entry = HistoryDealGetInteger(deal, DEAL_ENTRY);
         if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
            pl += HistoryDealGetDouble(deal, DEAL_PROFIT)
                + HistoryDealGetDouble(deal, DEAL_SWAP)
                + HistoryDealGetDouble(deal, DEAL_COMMISSION);
        }
     }
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      pl += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
     }
   return(pl);
  }

bool DailyLossHit()
  {
   if(MaxDailyLossPercent <= 0.0) return(false);
   double limit = AccountInfoDouble(ACCOUNT_BALANCE) * MaxDailyLossPercent / 100.0;
   return(TodayPL() <= -limit);
  }

double RoundToTick(double price)
  {
   double tick = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tick <= 0.0) return(NormalizeDouble(price, _Digits));
   return(NormalizeDouble(MathRound(price / tick) * tick, _Digits));
  }

//+------------------------------------------------------------------+
void TryEntry()
  {
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
     { g_lastMsg = "Algo Trading is OFF - press the 'Algo Trading' button at the top of MT5."; return; }

   int dir = Signal();
   if(dir == 0)                  { g_lastMsg = "Candles don't all agree - no trade this hour."; return; }
   if(HasOpenPosition())         { g_lastMsg = "Signal " + DirText(dir) + ", but a trade is already open on this pair."; return; }
   if(DailyLossHit())            { g_lastMsg = "Daily loss limit reached - no more trades today."; return; }
   if(MaxTradesPerDay > 0 && TradesToday() >= MaxTradesPerDay)
                                 { g_lastMsg = "Max trades for today reached on this pair."; return; }

   // --- stop loss distance from the average 1-hour candle size
   double atr[1];
   if(CopyBuffer(g_atrHandle, 0, 1, 1, atr) != 1 || atr[0] <= 0.0)
     { g_lastMsg = "ATR not ready yet - will try next hour."; return; }
   double stopDist = atr[0] * StopATRMultiplier;

   double minDist = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   if(stopDist < minDist * 1.5) stopDist = minDist * 1.5;

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0) { g_lastMsg = "No price - market may be closed."; return; }

   if(MaxSpreadOfStop > 0.0 && (ask - bid) > stopDist * MaxSpreadOfStop)
     { g_lastMsg = "Spread too wide right now - skipped."; return; }

   double price = (dir > 0) ? ask : bid;
   double sl    = RoundToTick(price - dir * stopDist);
   double tp    = RoundToTick(price + dir * stopDist * RewardRatio);

   // --- lot size so that hitting the stop loses RiskPercent of the balance
   ENUM_ORDER_TYPE type = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double lossPerLot = 0.0;
   if(!OrderCalcProfit(type, _Symbol, 1.0, price, sl, lossPerLot) || lossPerLot == 0.0)
     { g_lastMsg = "Could not work out the lot size."; return; }
   lossPerLot = MathAbs(lossPerLot);

   double riskMoney = AccountInfoDouble(ACCOUNT_BALANCE) * RiskPercent / 100.0;
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(step <= 0.0) step = 0.01;

   double lots = MathFloor((riskMoney / lossPerLot) / step) * step;
   int volDigits = (int)MathMax(0, MathCeil(-MathLog10(step)));
   lots = NormalizeDouble(lots, volDigits);

   if(lots < vmin)
     { g_lastMsg = "Account too small for this stop at " + DoubleToString(RiskPercent, 1) + "% risk - skipped (won't risk more)."; return; }
   if(lots > vmax) lots = vmax;

   double margin = 0.0;
   if(OrderCalcMargin(type, _Symbol, lots, price, margin) &&
      margin > AccountInfoDouble(ACCOUNT_MARGIN_FREE))
     { g_lastMsg = "Not enough free margin - skipped."; return; }

   bool ok = (dir > 0) ? g_trade.Buy(lots, _Symbol, 0.0, sl, tp, "TrendAlign")
                       : g_trade.Sell(lots, _Symbol, 0.0, sl, tp, "TrendAlign");

   if(ok && (g_trade.ResultRetcode() == TRADE_RETCODE_DONE || g_trade.ResultRetcode() == TRADE_RETCODE_PLACED))
      g_lastMsg = StringFormat("Opened %s %.2f lots  SL %s  TP %s", (dir > 0 ? "BUY" : "SELL"), lots,
                               DoubleToString(sl, _Digits), DoubleToString(tp, _Digits));
   else
      g_lastMsg = "Trade failed: " + g_trade.ResultRetcodeDescription();
  }

//+------------------------------------------------------------------+
//| Move stop loss to the entry price once profit reaches X times   |
//| the risk. The risk is worked out from the take profit.          |
//+------------------------------------------------------------------+
void ManageBreakEven()
  {
   double tick    = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double minDist = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;

      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl   = PositionGetDouble(POSITION_SL);
      double tp   = PositionGetDouble(POSITION_TP);
      if(tp <= 0.0) continue;

      double risk = MathAbs(tp - open) / RewardRatio;
      long   type = PositionGetInteger(POSITION_TYPE);

      if(type == POSITION_TYPE_BUY)
        {
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         double newSL = RoundToTick(open + tick);
         if(bid - open >= risk * BreakEvenAtR && (sl < newSL - tick / 2.0) && newSL < bid - minDist)
            g_trade.PositionModify(ticket, newSL, tp);
        }
      else if(type == POSITION_TYPE_SELL)
        {
         double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         double newSL = RoundToTick(open - tick);
         if(open - ask >= risk * BreakEvenAtR && (sl == 0.0 || sl > newSL + tick / 2.0) && newSL > ask + minDist)
            g_trade.PositionModify(ticket, newSL, tp);
        }
     }
  }

//+------------------------------------------------------------------+
void UpdatePanel()
  {
   // Skip the panel in fast backtests, and refresh it at most once a second otherwise.
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE)) return;
   static uint lastUpdate = 0;
   uint now = GetTickCount();
   if(lastUpdate != 0 && now - lastUpdate < 1000) return;
   lastUpdate = now;

   string s = "TrendAlign bot  |  " + _Symbol + "\n";
   s += "Last 1D candle: " + (UseD1 ? DirText(CandleDir(PERIOD_D1)) : "(ignored)") + "\n";
   s += "Last 4H candle: " + (UseH4 ? DirText(CandleDir(PERIOD_H4)) : "(ignored)") + "\n";
   s += "Last 1H candle: " + (UseH1 ? DirText(CandleDir(PERIOD_H1)) : "(ignored)") + "\n";
   s += StringFormat("Risk per trade: %.1f%%   Reward 1:%.1f\n", RiskPercent, RewardRatio);
   s += StringFormat("Today's bot P/L: %.2f %s\n", TodayPL(), AccountInfoString(ACCOUNT_CURRENCY));
   s += "Status: " + g_lastMsg;
   Comment(s);
  }
//+------------------------------------------------------------------+

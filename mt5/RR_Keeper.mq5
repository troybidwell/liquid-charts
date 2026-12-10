//+------------------------------------------------------------------+
//|                                                    RR_Keeper.mq5 |
//|  Keeps every trade's Take Profit and Stop Loss locked to one     |
//|  risk:reward ratio. Move the SL and the TP follows. Move the TP   |
//|  and the SL follows.                                             |
//+------------------------------------------------------------------+
#property version     "1.00"
#property description "Locks Take Profit to Stop Loss at your chosen risk:reward ratio."
#property description "Drag the SL and the TP follows. Drag the TP and the SL follows."

#include <Trade\Trade.mqh>

//====================================================================
//   >>>>>>>>>>   THIS IS THE ONE LINE YOU CHANGE   <<<<<<<<<<
//
//   1.0 = 1:1      2.0 = 1:2      3.0 = 1:3      (1.5 = 1:1.5, etc.)
//
input double RewardRatio = 2.0;   // Reward ratio (1 = 1:1, 2 = 1:2, 3 = 1:3)
//
//====================================================================

// Optional settings. You can leave these alone.
input bool TPCanMoveSL          = true;   // Dragging the TP moves the SL to keep the ratio
input bool ThisChartSymbolOnly  = false;  // Only manage trades on this chart's symbol
input bool IncludePendingOrders = true;   // Also manage pending (limit/stop) orders

//--- internal bookkeeping: what each trade looked like last time we checked
struct Tracked
  {
   ulong  ticket;
   bool   isOrder;
   double entry;
   double sl;
   double tp;
   bool   seen;
   ulong  waitUntil;   // short pause after we change a trade, so MT5 can catch up
  };

Tracked g_list[];
CTrade  g_trade;

// forward declarations
void   Scan();
string RatioText();

//+------------------------------------------------------------------+
int OnInit()
  {
   if(RewardRatio <= 0.0)
     {
      Alert("RR_Keeper: RewardRatio must be bigger than 0 (for example 1, 2 or 3).");
      return(INIT_PARAMETERS_INCORRECT);
     }
   ArrayResize(g_list, 0);          // start fresh so every trade is re-checked with the ratio
   EventSetMillisecondTimer(300);   // check trades about 3 times a second
   Comment("RR Keeper ON   |   Ratio 1:", RatioText());
   Scan();
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   Comment("");
  }

void OnTimer() { Scan(); }
void OnTick()  { Scan(); }

void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
  {
   Scan();
  }

//+------------------------------------------------------------------+
string RatioText()
  {
   string s = DoubleToString(RewardRatio, 2);
   // trim trailing zeros: "2.00" -> "2", "1.50" -> "1.5"
   while(StringLen(s) > 1 && StringGetCharacter(s, StringLen(s) - 1) == '0')
      s = StringSubstr(s, 0, StringLen(s) - 1);
   if(StringGetCharacter(s, StringLen(s) - 1) == '.')
      s = StringSubstr(s, 0, StringLen(s) - 1);
   return s;
  }

double NormPrice(const string sym, double price)
  {
   double tick = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   if(tick > 0.0)
      price = MathRound(price / tick) * tick;
   return NormalizeDouble(price, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS));
  }

bool SamePrice(const string sym, double a, double b)
  {
   double point = SymbolInfoDouble(sym, SYMBOL_POINT);
   return MathAbs(a - b) < point * 0.5;
  }

int FindTracked(ulong ticket, bool isOrder)
  {
   for(int i = 0; i < ArraySize(g_list); i++)
      if(g_list[i].ticket == ticket && g_list[i].isOrder == isOrder)
         return i;
   return -1;
  }

void Remember(ulong ticket, bool isOrder, double entry, double sl, double tp, ulong waitUntil)
  {
   int i = FindTracked(ticket, isOrder);
   if(i < 0)
     {
      i = ArraySize(g_list);
      ArrayResize(g_list, i + 1);
      g_list[i].ticket  = ticket;
      g_list[i].isOrder = isOrder;
     }
   g_list[i].entry = entry;
   g_list[i].sl    = sl;
   g_list[i].tp    = tp;
   g_list[i].seen  = true;
   g_list[i].waitUntil = waitUntil;
  }

//+------------------------------------------------------------------+
//| Work out the new SL/TP. Returns true if something should change. |
//+------------------------------------------------------------------+
bool Calculate(const string sym, bool isBuy, double entry, double sl, double tp,
               int idx, double &newSL, double &newTP)
  {
   bool known = (idx >= 0);

   // If the SL is already at breakeven or in profit, the trade has no
   // "risk" left to measure, so we leave it completely alone.
   if(sl > 0.0 && (isBuy ? sl >= entry : sl <= entry))
      return false;

   bool slMoved = !known
                  || !SamePrice(sym, sl, g_list[idx].sl)
                  || !SamePrice(sym, entry, g_list[idx].entry);
   bool tpMoved = known && !SamePrice(sym, tp, g_list[idx].tp);

   bool useSL = false, useTP = false;
   if(sl > 0.0 && slMoved)
      useSL = true;                       // SL was moved (or new trade): TP follows SL
   else if(tp > 0.0 && (tpMoved || !known))
     {
      if(TPCanMoveSL)
         useTP = true;                    // TP was moved: SL follows TP
      else if(sl > 0.0)
         useSL = true;                    // TP not allowed to lead: snap TP back to ratio
     }

   if(useSL)
     {
      double risk = isBuy ? entry - sl : sl - entry;
      if(risk <= 0.0) return false;
      newSL = sl;
      newTP = isBuy ? entry + risk * RewardRatio : entry - risk * RewardRatio;
     }
   else if(useTP)
     {
      double reward = isBuy ? tp - entry : entry - tp;
      if(reward <= 0.0) return false;
      double risk = reward / RewardRatio;
      newTP = tp;
      newSL = isBuy ? entry - risk : entry + risk;
     }
   else
      return false;

   if(newSL <= 0.0 || newTP <= 0.0)
      return false;

   newSL = NormPrice(sym, newSL);
   newTP = NormPrice(sym, newTP);
   return (!SamePrice(sym, newSL, sl) || !SamePrice(sym, newTP, tp));
  }

//+------------------------------------------------------------------+
bool ModifyPendingOrder(ulong ticket, double sl, double tp)
  {
   if(!OrderSelect(ticket)) return false;
   double          price     = OrderGetDouble(ORDER_PRICE_OPEN);
   double          stopLimit = OrderGetDouble(ORDER_PRICE_STOPLIMIT);
   ENUM_ORDER_TYPE_TIME tt   = (ENUM_ORDER_TYPE_TIME)OrderGetInteger(ORDER_TYPE_TIME);
   datetime        exp       = (datetime)OrderGetInteger(ORDER_TIME_EXPIRATION);
   return g_trade.OrderModify(ticket, price, sl, tp, tt, exp, stopLimit)
          && g_trade.ResultRetcode() == TRADE_RETCODE_DONE;
  }

//+------------------------------------------------------------------+
void ProcessOne(ulong ticket, bool isOrder, const string sym, bool isBuy,
                double entry, double sl, double tp)
  {
   int idx = FindTracked(ticket, isOrder);
   double newSL = 0.0, newTP = 0.0;
   ulong  waitUntil = 0;

   // We just changed this trade: give MT5 a moment to show the new values.
   if(idx >= 0 && GetTickCount64() < g_list[idx].waitUntil)
     {
      g_list[idx].seen = true;
      return;
     }

   if(Calculate(sym, isBuy, entry, sl, tp, idx, newSL, newTP))
     {
      bool ok;
      if(isOrder)
         ok = ModifyPendingOrder(ticket, newSL, newTP);
      else
         ok = g_trade.PositionModify(ticket, newSL, newTP)
              && g_trade.ResultRetcode() == TRADE_RETCODE_DONE;

      if(ok)
        {
         PrintFormat("RR_Keeper: #%I64u %s  SL=%s  TP=%s  (1:%s)", ticket, sym,
                     DoubleToString(newSL, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS)),
                     DoubleToString(newTP, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS)),
                     RatioText());
         sl = newSL;
         tp = newTP;
         waitUntil = GetTickCount64() + 1500;
        }
      else
         PrintFormat("RR_Keeper: could not update #%I64u %s (%s). It may be too close to price, "
                     "or Algo Trading is switched off.", ticket, sym,
                     g_trade.ResultRetcodeDescription());
     }
   // Remember what we saw so we only react when you move something again.
   Remember(ticket, isOrder, entry, sl, tp, waitUntil);
  }

//+------------------------------------------------------------------+
//| Look at every open trade and pending order.                      |
//+------------------------------------------------------------------+
void Scan()
  {
   for(int i = 0; i < ArraySize(g_list); i++)
      g_list[i].seen = false;

   //--- open positions
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      string sym = PositionGetString(POSITION_SYMBOL);
      if(ThisChartSymbolOnly && sym != _Symbol) continue;

      bool   isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double entry = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl    = PositionGetDouble(POSITION_SL);
      double tp    = PositionGetDouble(POSITION_TP);
      ProcessOne(ticket, false, sym, isBuy, entry, sl, tp);
     }

   //--- pending orders
   if(IncludePendingOrders)
     {
      for(int i = OrdersTotal() - 1; i >= 0; i--)
        {
         ulong ticket = OrderGetTicket(i);
         if(ticket == 0) continue;
         string sym = OrderGetString(ORDER_SYMBOL);
         if(ThisChartSymbolOnly && sym != _Symbol) continue;

         ENUM_ORDER_TYPE type = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
         bool isBuy;
         if(type == ORDER_TYPE_BUY_LIMIT || type == ORDER_TYPE_BUY_STOP || type == ORDER_TYPE_BUY_STOP_LIMIT)
            isBuy = true;
         else if(type == ORDER_TYPE_SELL_LIMIT || type == ORDER_TYPE_SELL_STOP || type == ORDER_TYPE_SELL_STOP_LIMIT)
            isBuy = false;
         else
            continue;   // market orders still being filled: skip

         // For stop-limit orders the real entry is the limit price.
         double entry = (type == ORDER_TYPE_BUY_STOP_LIMIT || type == ORDER_TYPE_SELL_STOP_LIMIT)
                        ? OrderGetDouble(ORDER_PRICE_STOPLIMIT)
                        : OrderGetDouble(ORDER_PRICE_OPEN);
         double sl = OrderGetDouble(ORDER_SL);
         double tp = OrderGetDouble(ORDER_TP);
         ProcessOne(ticket, true, sym, isBuy, entry, sl, tp);
        }
     }

   //--- forget trades that have closed
   for(int i = ArraySize(g_list) - 1; i >= 0; i--)
      if(!g_list[i].seen)
         ArrayRemove(g_list, i, 1);
  }
//+------------------------------------------------------------------+

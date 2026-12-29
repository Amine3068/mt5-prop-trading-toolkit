//+------------------------------------------------------------------+
//|                                 ATR_Chandelier_Trailing_Stop.mq5 |
//|                                        Copyright Aminou Tcha Abi |
//|                     https://www.mql5.com/en/users/electron3068   |
//+------------------------------------------------------------------+
#ifndef CHAND_UNIT_TEST
#property copyright   "Copyright Aminou Tcha Abi"
#property link        "https://www.mql5.com/en/users/electron3068"
#property version     "1.00"
#property description "Self-contained ATR Chandelier Trailing Stop with Wilder smoothing, regime flips,"
#property description "zero-handle bit-exact incremental buffers, auto Dark/Light badge and 5 iCustom outputs."
#property indicator_chart_window
#property indicator_buffers 8
#property indicator_plots   5

#property indicator_label1  "Long Stop"
#property indicator_type1   DRAW_LINE
#property indicator_color1  C'16,185,129'
#property indicator_style1  STYLE_SOLID
#property indicator_width1  2

#property indicator_label2  "Short Stop"
#property indicator_type2   DRAW_LINE
#property indicator_color2  C'239,68,68'
#property indicator_style2  STYLE_SOLID
#property indicator_width2  2

#property indicator_label3  "Flip Long"
#property indicator_type3   DRAW_ARROW
#property indicator_color3  C'16,185,129'
#property indicator_width3  2

#property indicator_label4  "Flip Short"
#property indicator_type4   DRAW_ARROW
#property indicator_color4  C'239,68,68'
#property indicator_width4  2

#property indicator_label5  "RegimeDir"
#property indicator_type5   DRAW_NONE
#endif

//--- Enumerations
enum ENUM_CH_THEME
  {
   CH_THEME_AUTO  = 0, // Auto-Detect Chart Dark/Light
   CH_THEME_DARK  = 1, // Obsidian Dark
   CH_THEME_LIGHT = 2  // Clean Light
  };

enum ENUM_CH_CORNER
  {
   CH_TOP_LEFT     = 0, // Top Left
   CH_TOP_RIGHT    = 1, // Top Right
   CH_BOTTOM_LEFT  = 2, // Bottom Left
   CH_BOTTOM_RIGHT = 3  // Bottom Right
  };

//--- Inputs
input group "=== 1. Chandelier Exit Parameters ==="
input int            InpLookback        = 22;             // Highest-High / Lowest-Low lookback
input int            InpAtrPeriod       = 14;             // Wilder ATR period
input double         InpAtrMult         = 3.0;            // ATR distance multiplier
input bool           InpShowFlipArrows  = true;           // Show regime reversal dots

input group "=== 2. Compact Status Badge & Theme ==="
input bool           InpShowBadge       = true;           // Show live stop / ATR badge
input ENUM_CH_THEME  InpTheme           = CH_THEME_AUTO;  // Color palette mode
input ENUM_CH_CORNER InpBadgeCorner     = CH_TOP_RIGHT;   // Badge corner anchor
input int            InpBadgeX          = 14;             // Badge horizontal margin (px)
input int            InpBadgeY          = 20;             // Badge vertical margin (px)

//--- Constants
#define CHAND_PFX     "CHAND_"
#define CHAND_BADGE_W 236
#define CHAND_BADGE_H 68

//--- Plotted Indicator Buffers (0..4) + Internal State Buffers (5..7)
double BufLongStop[];
double BufShortStop[];
double BufFlipLong[];
double BufFlipShort[];
double BufDir[];
double CalcAtr[];
double CalcLongRaw[];
double CalcShortRaw[];

//--- Runtime State
bool   g_darkTheme   = true;
bool   g_badgeBuilt  = false;
int    g_lastDir     = 1;
double g_lastStop    = 0.0;
double g_lastAtr     = 0.0;
double g_lastDistAtr = 0.0;
ulong  g_lastThemeMs = 0;

//+------------------------------------------------------------------+
//| Pure Calculation Helpers (directly tested via CHAND_UNIT_TEST)   |
//+------------------------------------------------------------------+
double TrueRangeBar(const double high,
                    const double low,
                    const double prevClose)
  {
   double r1 = high - low;
   double r2 = MathAbs(high - prevClose);
   double r3 = MathAbs(low  - prevClose);
   return MathMax(r1, MathMax(r2, r3));
  }

void StepChandelierBar(const double hh,
                       const double ll,
                       const double atr,
                       const double mult,
                       const double close,
                       const double prevClose,
                       const int prevDir,
                       const double prevLongStop,
                       const double prevShortStop,
                       int &outDir,
                       double &outLongStop,
                       double &outShortStop,
                       bool &outFlipped)
  {
   double m = MathMax(0.0, mult);
   double rawLong  = hh - m * atr;
   double rawShort = ll + m * atr;

   // Monotonic ratchet while price stays on the active side of the prior stop
   double longStop  = (prevLongStop > 0.0 && prevClose > prevLongStop)
                      ? MathMax(rawLong, prevLongStop)
                      : rawLong;
   double shortStop = (prevShortStop > 0.0 && prevClose < prevShortStop)
                      ? MathMin(rawShort, prevShortStop)
                      : rawShort;

   int dir = (prevDir == 0) ? 1 : prevDir;
   bool flipped = false;

   if(dir <= 0 && prevShortStop > 0.0 && close > prevShortStop)
     {
      dir = 1;
      flipped = true;
     }
   else
      if(dir >= 0 && prevLongStop > 0.0 && close < prevLongStop)
        {
         dir = -1;
         flipped = true;
        }

   outDir       = dir;
   outLongStop  = longStop;
   outShortStop = shortStop;
   outFlipped   = flipped;
  }

ENUM_BASE_CORNER BaseCornerFromCh(const ENUM_CH_CORNER c)
  {
   if(c == CH_TOP_RIGHT)
      return CORNER_RIGHT_UPPER;
   if(c == CH_BOTTOM_LEFT)
      return CORNER_LEFT_LOWER;
   if(c == CH_BOTTOM_RIGHT)
      return CORNER_RIGHT_LOWER;
   return CORNER_LEFT_UPPER;
  }

//+------------------------------------------------------------------+
//| Visual Theme & Badge Helpers                                     |
//+------------------------------------------------------------------+
bool IsChartBgLight()
  {
   long bg = ChartGetInteger(0, CHART_COLOR_BACKGROUND, 0);
   int r = (int)(bg & 0xFF);
   int g = (int)((bg >> 8) & 0xFF);
   int b = (int)((bg >> 16) & 0xFF);
   return ((0.299 * r + 0.587 * g + 0.114 * b) > 140.0);
  }

void DeleteChObjects()
  {
   int total = ObjectsTotal(0, 0, -1);
   for(int i = total - 1; i >= 0; i--)
     {
      string nm = ObjectName(0, i, 0, -1);
      if(StringFind(nm, CHAND_PFX) == 0)
         ObjectDelete(0, nm);
     }
  }

void ApplyPlotThemeColors()
  {
   color cLong  = g_darkTheme ? C'16,185,129' : C'5,150,105';
   color cShort = g_darkTheme ? C'239,68,68'  : C'220,38,38';

   PlotIndexSetInteger(0, PLOT_LINE_COLOR, cLong);
   PlotIndexSetInteger(1, PLOT_LINE_COLOR, cShort);
   PlotIndexSetInteger(2, PLOT_LINE_COLOR, cLong);
   PlotIndexSetInteger(3, PLOT_LINE_COLOR, cShort);

   PlotIndexSetInteger(2, PLOT_DRAW_TYPE, InpShowFlipArrows ? DRAW_ARROW : DRAW_NONE);
   PlotIndexSetInteger(3, PLOT_DRAW_TYPE, InpShowFlipArrows ? DRAW_ARROW : DRAW_NONE);
   PlotIndexSetInteger(2, PLOT_ARROW, 159);
   PlotIndexSetInteger(3, PLOT_ARROW, 159);
  }

void BuildBadge()
  {
   DeleteChObjects();
   if(!InpShowBadge)
     {
      g_badgeBuilt = false;
      return;
     }

   ENUM_BASE_CORNER corner = BaseCornerFromCh(InpBadgeCorner);
   bool rightEdge = (InpBadgeCorner == CH_TOP_RIGHT || InpBadgeCorner == CH_BOTTOM_RIGHT);
   bool botEdge   = (InpBadgeCorner == CH_BOTTOM_LEFT || InpBadgeCorner == CH_BOTTOM_RIGHT);
   int rectX = rightEdge ? (InpBadgeX + CHAND_BADGE_W) : InpBadgeX;
   int rectY = botEdge   ? (InpBadgeY + CHAND_BADGE_H) : InpBadgeY;
   int padX  = rightEdge ? (rectX - 10) : (InpBadgeX + 10);
   int topY  = botEdge   ? (InpBadgeY + CHAND_BADGE_H - 7) : (InpBadgeY + 7);
   int dir   = botEdge   ? -1 : 1;

   color cBg  = g_darkTheme ? C'11,16,28'    : C'248,250,252';
   color cHdr = g_darkTheme ? C'20,28,45'    : C'241,245,249';
   color cBrd = g_darkTheme ? C'40,54,82'    : C'203,213,225';
   color cTxt = g_darkTheme ? C'241,245,249' : C'15,23,42';
   color cMut = g_darkTheme ? C'148,163,184' : C'71,85,105';
   color cAcc = g_darkTheme ? C'16,185,129'  : C'5,150,105';

   string nmBg = CHAND_PFX + "BG";
   ObjectCreate(0, nmBg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, nmBg, OBJPROP_CORNER, corner);
   ObjectSetInteger(0, nmBg, OBJPROP_XDISTANCE, rectX);
   ObjectSetInteger(0, nmBg, OBJPROP_YDISTANCE, rectY);
   ObjectSetInteger(0, nmBg, OBJPROP_XSIZE, CHAND_BADGE_W);
   ObjectSetInteger(0, nmBg, OBJPROP_YSIZE, CHAND_BADGE_H);
   ObjectSetInteger(0, nmBg, OBJPROP_BGCOLOR, cBg);
   ObjectSetInteger(0, nmBg, OBJPROP_COLOR, cBrd);
   ObjectSetInteger(0, nmBg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, nmBg, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nmBg, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, nmBg, OBJPROP_BACK, false);

   string nmHdr = CHAND_PFX + "HDR";
   ObjectCreate(0, nmHdr, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, nmHdr, OBJPROP_CORNER, corner);
   ObjectSetInteger(0, nmHdr, OBJPROP_XDISTANCE, rectX);
   ObjectSetInteger(0, nmHdr, OBJPROP_YDISTANCE, rectY);
   ObjectSetInteger(0, nmHdr, OBJPROP_XSIZE, CHAND_BADGE_W);
   ObjectSetInteger(0, nmHdr, OBJPROP_YSIZE, 22);
   ObjectSetInteger(0, nmHdr, OBJPROP_BGCOLOR, cHdr);
   ObjectSetInteger(0, nmHdr, OBJPROP_COLOR, cBrd);
   ObjectSetInteger(0, nmHdr, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, nmHdr, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nmHdr, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, nmHdr, OBJPROP_BACK, false);

   string lblNames[3] = {"TITLE", "VAL", "INFO"};
   string lblTxts[3]  = {"CHANDELIER ATR STOP", "LONG  |  Stop: --", "Dist: --  |  ATR: --"};
   int    lblOffs[3]  = {0, 21, 40};
   int    lblSizes[3] = {8, 8, 7};
   bool   lblBolds[3] = {true, true, false};
   color  lblClrs[3]  = {cTxt, cAcc, cMut};

   for(int i = 0; i < 3; i++)
     {
      string nm = CHAND_PFX + lblNames[i];
      ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, nm, OBJPROP_CORNER, corner);
      ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, padX);
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, topY + dir * lblOffs[i]);
      ObjectSetString(0, nm, OBJPROP_TEXT, lblTxts[i]);
      ObjectSetString(0, nm, OBJPROP_FONT, lblBolds[i] ? "Segoe UI Bold" : "Segoe UI");
      ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, lblSizes[i]);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, lblClrs[i]);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, nm, OBJPROP_BACK, false);
     }
   g_badgeBuilt = true;
  }

void UpdateBadge()
  {
   if(!InpShowBadge)
      return;
   if(!g_badgeBuilt)
      BuildBadge();

   int digs = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   color cDir = (g_lastDir >= 0) ? (g_darkTheme ? C'16,185,129' : C'5,150,105')
                : (g_darkTheme ? C'239,68,68' : C'220,38,38');
   string dStr = (g_lastDir >= 0) ? "LONG" : "SHORT";

   string nmVal = CHAND_PFX + "VAL";
   if(ObjectFind(0, nmVal) >= 0)
     {
      ObjectSetString(0, nmVal, OBJPROP_TEXT,
                      StringFormat("%s  |  Stop: %s", dStr, DoubleToString(g_lastStop, digs)));
      ObjectSetInteger(0, nmVal, OBJPROP_COLOR, cDir);
     }

   string nmInfo = CHAND_PFX + "INFO";
   if(ObjectFind(0, nmInfo) >= 0)
      ObjectSetString(0, nmInfo, OBJPROP_TEXT,
                      StringFormat("Dist: %+.2f ATR  |  ATR(%d): %s",
                                   g_lastDistAtr, MathMax(2, InpAtrPeriod), DoubleToString(g_lastAtr, digs)));
  }

//+------------------------------------------------------------------+
//| MT5 Lifecycle Handlers (excluded under CHAND_UNIT_TEST)          |
//+------------------------------------------------------------------+
#ifndef CHAND_UNIT_TEST
int OnInit()
  {
   SetIndexBuffer(0, BufLongStop,  INDICATOR_DATA);
   SetIndexBuffer(1, BufShortStop, INDICATOR_DATA);
   SetIndexBuffer(2, BufFlipLong,  INDICATOR_DATA);
   SetIndexBuffer(3, BufFlipShort, INDICATOR_DATA);
   SetIndexBuffer(4, BufDir,       INDICATOR_DATA);
   SetIndexBuffer(5, CalcAtr,      INDICATOR_CALCULATIONS);
   SetIndexBuffer(6, CalcLongRaw,  INDICATOR_CALCULATIONS);
   SetIndexBuffer(7, CalcShortRaw, INDICATOR_CALCULATIONS);

   for(int p = 0; p < 5; p++)
      PlotIndexSetDouble(p, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   IndicatorSetString(INDICATOR_SHORTNAME, "ATR Chandelier Stop");
   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);

   g_darkTheme = (InpTheme == CH_THEME_AUTO) ? (!IsChartBgLight()) : (InpTheme == CH_THEME_DARK);
   ApplyPlotThemeColors();
   BuildBadge();
   EventSetTimer(1);
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   DeleteChObjects();
   ChartRedraw(0);
  }

void OnTimer()
  {
   ulong now = GetTickCount64();
   if(InpTheme == CH_THEME_AUTO && (g_lastThemeMs == 0 || now - g_lastThemeMs >= 1000))
     {
      g_lastThemeMs = now;
      bool wantDark = !IsChartBgLight();
      if(wantDark != g_darkTheme)
        {
         g_darkTheme = wantDark;
         ApplyPlotThemeColors();
         BuildBadge();
         UpdateBadge();
         ChartRedraw(0);
        }
     }
  }

int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
  {
   int lb   = MathMax(2, InpLookback);
   int aPer = MathMax(2, InpAtrPeriod);
   int minBars = MathMax(lb, aPer) + 2;
   if(rates_total < minBars)
      return 0;

   int start = (prev_calculated <= minBars || prev_calculated > rates_total) ? 0 : (prev_calculated - 1);
   if(start == 0)
     {
      for(int k = 0; k < rates_total; k++)
        {
         BufLongStop[k]  = EMPTY_VALUE;
         BufShortStop[k] = EMPTY_VALUE;
         BufFlipLong[k]  = EMPTY_VALUE;
         BufFlipShort[k] = EMPTY_VALUE;
         BufDir[k]       = 0.0;
         CalcAtr[k]      = 0.0;
         CalcLongRaw[k]  = 0.0;
         CalcShortRaw[k] = 0.0;
        }
     }

   for(int i = start; i < rates_total; i++)
     {
      // 1. Self-contained Wilder ATR
      if(i == 0)
        {
         CalcAtr[0] = high[0] - low[0];
         continue;
        }
      double tr = TrueRangeBar(high[i], low[i], close[i - 1]);
      if(i < aPer)
        {
         CalcAtr[i] = ((CalcAtr[i - 1] * i) + tr) / (i + 1);
         continue;
        }
      if(i == aPer)
        {
         double sumTr = 0.0;
         for(int j = 1; j <= aPer; j++)
            sumTr += TrueRangeBar(high[j], low[j], close[j - 1]);
         CalcAtr[i] = sumTr / aPer;
        }
      else
         CalcAtr[i] = (CalcAtr[i - 1] * (aPer - 1) + tr) / aPer;

      if(i < minBars - 1)
         continue;

      // 2. Highest high / lowest low over lookback window
      double hh = high[i];
      double ll = low[i];
      for(int j = i - lb + 1; j < i; j++)
        {
         if(j < 0)
            continue;
         if(high[j] > hh)
            hh = high[j];
         if(low[j] < ll)
            ll = low[j];
        }

      // 3. Monotonic Chandelier ratchet & flip state machine
      int prevDir = (i > 0) ? (int)BufDir[i - 1] : 1;
      double prevL = (i > 0) ? CalcLongRaw[i - 1] : 0.0;
      double prevS = (i > 0) ? CalcShortRaw[i - 1] : 0.0;

      int dir = 1;
      double longStop = 0.0, shortStop = 0.0;
      bool flipped = false;
      StepChandelierBar(hh, ll, CalcAtr[i], InpAtrMult, close[i], close[i - 1],
                        prevDir, prevL, prevS, dir, longStop, shortStop, flipped);

      CalcLongRaw[i]  = longStop;
      CalcShortRaw[i] = shortStop;
      BufDir[i]       = (double)dir;

      BufLongStop[i]  = (dir > 0) ? longStop  : EMPTY_VALUE;
      BufShortStop[i] = (dir < 0) ? shortStop : EMPTY_VALUE;
      BufFlipLong[i]  = (flipped && dir > 0) ? longStop  : EMPTY_VALUE;
      BufFlipShort[i] = (flipped && dir < 0) ? shortStop : EMPTY_VALUE;

      if(i == rates_total - 1)
        {
         g_lastDir     = dir;
         g_lastStop    = (dir > 0) ? longStop : shortStop;
         g_lastAtr     = CalcAtr[i];
         g_lastDistAtr = (CalcAtr[i] > 1e-12) ? ((close[i] - g_lastStop) / CalcAtr[i]) : 0.0;
        }
     }

   UpdateBadge();
   return rates_total;
  }
#endif
//+------------------------------------------------------------------+

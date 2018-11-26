# Grid de Ordens Avançado em MQL5

Classe avançada para gerenciamento de **Grid e DCA (Dollar Cost Averaging)** em Expert Advisors no MetaTrader 5.

## Descrição

`CAdvancedGridManager.mqh` automatiza a recuperação de posições negativas ao abrir novos níveis de grid baseados em distâncias **fixas** ou **dinâmicas por volatilidade (ATR)**. Gerencia o Take Profit global da cesta de ordens pelo **Preço Médio ponderado** e escala os lotes dos novos níveis dinamicamente.

---

## Modos de operação

| Modo | Enum | Descrição |
|------|------|-----------|
| **Fixo** | `GRID_FIXED` | Distância fixa em pontos entre os níveis do grid |
| **Dinâmico** | `GRID_ATR` | Distância dinâmica baseada no multiplicador do ATR (volatilidade real) |

---

## Como usar

### 1. Incluir o arquivo no EA

```cpp
#include "CAdvancedGridManager.mqh"
```

### 2. Declarar e inicializar

```cpp
CAdvancedGridManager g_grid;

int OnInit()
{
   g_grid.Init(_Symbol, InpMagic);

   // Exemplo: Grid fixo
   // Distância 100 pts | Lote x2 | Máx 5 ordens | TP global 200 pts
   g_grid.SetGridFixed(100.0, 2.0, 5, 200);

   return INIT_SUCCEEDED;
}
```

### 3. Chamar no OnTick

```cpp
void OnTick()
{
   g_grid.Update();
}
```

---

## Exemplos de configuração

### Grid com Distância Fixa
```cpp
// Distância 150 pontos entre níveis
// Multiplicador de lote 1.5x (ex: 0.01 -> 0.015 -> 0.022...)
// Máximo 6 ordens na cesta
// Take Profit global 300 pontos acima do preço médio
g_grid.SetGridFixed(150.0, 1.5, 6, 300);
```

### Grid com Distância Dinâmica por ATR
```cpp
// ATR de 14 períodos no H1, multiplicado por 1.5
// Lote dobra a cada nível (Martingale Grid)
// Máximo 5 ordens | TP global 200 pontos
g_grid.SetGridATR(1.5, 14, PERIOD_H1, 2.0, 5, 200);
```

### Desligar o grid em runtime
```cpp
g_grid.Disable();
```

---

## Lógica interna

### Cálculo do Preço Médio (Breakeven Ponderado)
```
PrecoMedio = Σ(PrecoAbertura × Volume) / ΣVolume
```

### Expansão de Nível (DCA)
- Identifica o nível extremo da cesta (compra mais baixa ou venda mais alta)
- Verifica se o preço atual se afastou da distância configurada
- Abre novo nível com lote escalado: `ProximoLote = PrimeiroLote × Multiplicador^NivelAtual`

### Take Profit Global
- Calculado dinamicamente sobre o preço médio da cesta inteira
- Fecha **todas as posições** da cesta quando o lucro consolidado atinge o alvo
- Gerencia cestas de **compra e venda separadamente**

---

## Recursos técnicos

- **Dois modos de distância**: fixo em pontos ou dinâmico via ATR (`iATR`)
- **Preço médio ponderado por volume**: cálculo preciso do breakeven matemático
- **Take Profit global da cesta**: fecha todas as posições ao mesmo tempo no alvo
- **Escalonamento de lote**: multiplicação exponencial baseada no primeiro lote aberto
- **Anti-spam de ordens**: bloqueio de 5 segundos entre aberturas consecutivas
- **Normalização de lote**: respeita `SYMBOL_VOLUME_MIN`, `MAX` e `STEP` do broker
- **Filling automático**: `SetTypeFillingBySymbol()` evita erro 10030 em brokers restritivos
- **Gestão segura de handle ATR**: libera o indicador no destrutor

---

## Compatibilidade

- MetaTrader 5
- MQL5
- Qualquer símbolo e timeframe

---

## Autor

**Maicon Machado** — Desenvolvedor de software com foco em automação financeira e sistemas de alto desempenho.

Áreas de atuação:

- **Expert Advisors e Indicadores** para MetaTrader 5 (MQL5/MQL4)
- **Robôs e automação** em Python (bots, scripts, integração com APIs)
- **Software e aplicativos desktop** para Windows
- **Desenvolvimento Web** (aplicações e sistemas web)
- **Planilhas avançadas** com automação e integrações
- **Desenvolvimento em C++** — performance e sistemas de baixo nível

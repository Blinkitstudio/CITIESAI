# Cities AI — API de simulación

Motor de simulación política, económica y social del intendente. Vive entero
en `simulation/` y no depende de escenas, nodos, shaders ni recursos gráficos.
El motor gráfico lo consume con **señales** y **diccionarios de datos**.

- GDScript para Godot 4.4 o superior. No usa `class_name`, así no choca con
  nombres globales: todo se carga con `preload`.
- Sin APIs externas ni modelos de lenguaje.
- Simulación agregada por distrito. La economía se actualiza una vez por mes
  simulado, nunca por cuadro. Un mes de Buenos Aires cuesta unos 10 ms.
- Determinista: misma ciudad, misma semilla y mismas acciones en los mismos
  meses dan el mismo estado. Hay un único `RandomNumberGenerator` por partida,
  y su estado se guarda con la partida.

## Archivos

| Ruta | Qué es |
|---|---|
| `simulation/sim_engine.gd` | Fachada pública: partida, señales, acciones, consultas, guardado. |
| `simulation/sim_driver.gd` | `Node` opcional que avanza meses con un `Timer` (pausa, velocidad). |
| `simulation/actions.gd` | Acciones del intendente, proyectos de ley y decisiones. |
| `simulation/api/snapshot_builder.gd` | Arma los payloads para el motor gráfico. |
| `simulation/adapters/legacy_city_adapter.gd` | Misma interfaz que `city.gd`, montada sobre el motor nuevo. |
| `simulation/core/` | Carga de ciudades (`city_loader.gd`) y matemática común (`sim_math.gd`). |
| `simulation/systems/` | Servicios, transporte, economía, población, inmobiliario, inversores, presupuesto, política, elecciones y eventos. |
| `simulation/data/catalog.gd` | Catálogo: edificios, ministerios, modelos económicos, obras, promesas. |
| `simulation/data/cities/*.json` | Ciudades configurables. |
| `tests/simulation/` | Pruebas automatizadas. |

## Uso mínimo

```gdscript
const SimEngine = preload("res://simulation/sim_engine.gd")
var sim = SimEngine.new()

func _ready():
    sim.new_game("buenos_aires", 1234)            # ciudad, semilla, opciones
    sim.district_updated.connect(_on_district)    # un payload por distrito y mes
    sim.construction_started.connect(_on_build)
    sim.building_abandoned.connect(_on_abandoned)

func _on_next_month_button():
    sim.advance_month()                           # o usar sim_driver.gd
```

Con el nodo de tiempo:

```gdscript
var driver = preload("res://simulation/sim_driver.gd").new()
add_child(driver)
driver.seconds_per_month = 2.0
driver.start_game("sao_paulo", 7)
driver.engine.month_advanced.connect(_on_month)
driver.speed = 4.0      # 0 pausa
```

### Ciudades

`SimEngine.available_cities()` devuelve:

- `buenos_aires`: prioridad 1. Tiene 15 comunas, la Legislatura porteña de 60 bancas con renovación parcial, y subte, trenes y Metrobus.
- `sao_paulo`: 12 macroáreas y una Câmara Municipal de 55 bancas, con balotaje.
- `new_york`: 10 áreas de los cinco boroughs, City Council de 51 bancas, sin balotaje ni intervención federal.
- `ciudad_de_mexico`: 12 áreas que agrupan las 16 alcaldías, mandato de 6 años sin reelección.
- `puerto_sur`: la ciudad del prototipo, con 9 distritos en grilla 3×3 y los mismos nombres que `city.gd`.

Cada JSON define macroeconomía (inflación, tasa, crecimiento, volatilidad,
desempleo), salarios, alquileres, impuestos, presupuesto, servicios
`[presupuesto, calidad, participación privada]`, instituciones, partidos,
líderes (gobernación y presidencia), distritos y líneas de transporte. Los
valores son aproximados y la escala está comprimida.

### Opciones de partida

`new_game(city_id, seed, options)`:

| Opción | Valores | Efecto |
|---|---|---|
| `institutions` | `"completo"` (defecto) / `"simplificado"` | En `completo` las leyes pasan por el Concejo; en `simplificado` toda acción se ejecuta al instante. |
| `term_limits` | `true` / `false` | Límite de mandatos de la ciudad. |
| `game_over_stops` | `true` / `false` | Si el fin de partida (derrota, destitución, quiebra) detiene la simulación. |
| `events` | `true` / `false` | Eventos dinámicos. |

## Señales

| Señal | Argumentos | Cuándo |
|---|---|---|
| `month_advanced` | `summary: Dictionary` | Al final de cada mes, con el resumen de la ciudad. |
| `district_updated` | `district_id: int, data: Dictionary` | Cada mes, una vez por distrito (payload abajo). |
| `construction_started` | `district_id, project` | Un inversor o el Estado empieza una obra en uno o más lotes. |
| `construction_finished` | `district_id, project` | La obra terminó: los lotes ya tienen el tipo y los pisos nuevos. |
| `construction_cancelled` | `district_id, project` | Obra paralizada más de 18 meses y abandonada. |
| `building_abandoned` | `district_id, lot_id, building_type` | Un edificio quedó abandonado por deterioro y falta de demanda. |
| `transport_line_opened` | `line` | Se inauguró una línea nueva. |
| `event_triggered` | `event` | Evento dinámico: inundación, recesión, protesta, huelga, escándalo, etc. |
| `decision_required` | `decision` | El jugador debe elegir una opción (ver Decisiones). |
| `law_voted` | `bill` | El Concejo votó un proyecto (`status`: `aprobada` / `rechazada`). |
| `election_held` | `result` | Elección de intendente: `shares`, `winner`, `runoff`, `second_round`. |
| `game_over` | `reason: String` | Fin de partida. |
| `simulation_signal` | `data` | Todas las notificaciones internas sin filtrar, para depuración o UI. |

Además de las señales con nombre, `simulation_signal` entrega estos tipos:
`bill_proposed`, `budget_voted`, `council_election`, `campaign_started`,
`public_work_started`, `public_work_finished`, `regime_changed`,
`leader_changed`, `promise_evaluated` y `decision_resolved`.

## Payload por distrito (`district_updated`, `get_district_snapshot(id)`)

Claves pedidas por el motor gráfico:

```gdscript
{
  "district_id": 0,
  "population": 255000,
  "unemployment": 0.091,         # 0-1
  "crime": 62,                   # 0-100
  "education": 64,               # 0-100
  "land_value": 2900,            # USD/m² nominal
  "housing_demand": 0.5,         # 0-1
  "office_demand": 0.5,          # 0-1
  "industrial_demand": 0.0,      # 0-1 (0 si la zonificación no admite industria)
  "investment": 35,              # 0-100, índice de inversión privada de los últimos 12 meses
  "approval": 48,                # 0-100, aprobación del intendente en el distrito
  "construction_projects": [
    {"project_id": 12, "lot_ids": [3, 4], "type": "apartments", "floors": 14,
     "progress": 0.35, "months_left": 9, "owner": "Grupo Austral", "public": false, "stalled": false}
  ],
  "abandoned_buildings": [
    {"lot_id": 7, "type": "factory", "floors": 2, "since_month": 31, "condition": 18}
  ]
}
```

Extras para colorear capas o animar:

- `name`, `code`, `retail_demand`, `hotel_demand`, `happiness`, `income`
- `rent_m2`, `vacancy`, `gentrification`, `pollution`, `congestion`, `commute_minutes`
- `accessibility`, `condition`, `infrastructure`, `health`
- `classes` (baja, media, alta) y `ages` (joven, adulto, mayor), como proporciones
- `protests`, `lots_by_type`, `zoning`, `flood_risk`, `position`

`position` es la coordenada `[x, y]` de referencia del distrito en el JSON de
la ciudad, de 0 a 100. Le sirve a Codex para ubicar el distrito en su mapa.

### Lotes (`get_lots(district_id)`)

Cada distrito tiene una grilla de lotes. `lot_id = district_id * 1000 + índice`.

```gdscript
{"lot_id": 1012, "x": 4, "y": 1, "type": "offices", "floors": 22, "condition": 71,
 "occupancy": 0.86, "owner": "Fondo Meridiano", "public": false,
 "under_construction": false, "project_id": -1, "abandoned": false, "label": "Oficinas"}
```

Valores de `type`: `vacant`, `house`, `apartments`, `offices`, `retail`,
`mixed`, `hotel`, `factory`, `warehouse`, `informal`. Un proyecto puede ocupar
varios lotes contiguos (`lot_ids`): mostrarlo como un solo edificio. La escala
está comprimida: un lote representa varias manzanas.

## Resumen de ciudad (`get_city_summary()`, `month_advanced`)

Claves principales:

- Generales: `city`, `month`, `date {year, month}`, `population`
- Economía: `unemployment`, `inflation_annual`, `price_index`, `real_wage`, `consumer_power`, `gdp_month`, `exports`, `imports`, `private_investment`, `bankruptcies_month`, `inequality` (Gini), `confidence`, `tourism`
- Ciudad: `crime`, `land_value`, `abandoned_buildings`, `bubble`
- `budget`: `cash`, `debt`, `revenue`, `expenses`, `balance`, `rating`, `interest_rate`, `revenue_detail`, `expense_detail`, `frozen_months`, `arrears`
- `policy`: impuestos, modelo económico, control de alquileres, tarifa, peaje, enfoque policial
- `services`: por ministerio, `budget`, `quality` (0-100), `private_share` y `strike`
- `transport`: `lines`, `car_share`, `commute_minutes`, `ridership_month`
- `politics`: `regime`, `approval`, `approval_by_class`, `political_capital`, `corruption`, `institutional_crisis`, `resistance`, `next_election`, `campaign`, `parties` (con bancas y encuestas), `bills`, `leaders`, `protests`, `terms_won`, `trust`
- `mayor`: `ideology` (etiqueta), `econ` y `social` (-1 a 1), `party`, `months_in_office`
- Otros: `decisions`, `news` (últimas 8), `game_over`

Toda la serie mensual está en `get_history()`, útil para gráficos.

## Acciones (`apply_action(dict) -> {ok, message, ...}`)

Con `institutions = "completo"` y en democracia, las acciones legislativas
crean un proyecto en el Concejo y devuelven `{"ok": true, "pending": true,
"bill_id": N}`. El proyecto se vota al mes siguiente según las bancas, la
ideología de cada partido, la aprobación del intendente, las concesiones y la
disciplina partidaria. En emergencia o dictadura se gobierna por decreto.

**Legislativas** (pasan por el Concejo):

| `type` | Parámetros |
|---|---|
| `set_tax` | `tax` (`property`, `commercial`, `industrial`), `rate` |
| `set_privatization` | `ministry`, `share` (0-1) |
| `set_economic_model` | `model`: `privatizacion_total`, `liberal`, `mixta`, `socialdemocrata`, `socialismo`, `comunismo` |
| `set_rent_control` | `level` 0-2 |
| `set_zoning` | `district`, `max_floors`, `industry` (bool) |
| `set_toll` | `value` (por viaje, a precios iniciales) |
| `set_vacant_land_tax` | `rate` |
| `set_business_regulation`, `set_env_regulation` | `value` 0-1 |
| `set_price_controls` | `enabled` |
| `expropriate` | — |
| `term_limit_reform` | — (mayoría especial) |
| `postpone_elections` | `months` (mayoría especial) |
| `approve_debt` | `amount` |
| `build_transport` con `mode` `subway` o `train` | `stops` (distritos), `name` |

**Ejecutivas** (inmediatas):

| `type` | Parámetros |
|---|---|
| `set_ministry_budget` | `ministry`, `budget` (M/mes). Sin presupuesto aprobado no se puede subir. |
| `set_police_approach` | `approach`: `comunitaria`, `equilibrada`, `mano_dura` |
| `set_fare` | `value` |
| `set_social_tariff`, `set_budget_indexation` | `enabled` |
| `set_transparency` | `value` 0-1 |
| `incentive_reform` | — |
| `public_work` | `kind`, `district` |
| `build_transport` | `mode` `bus` o `brt`, `stops`, `name` |
| `borrow` | `amount` (dentro del límite; si lo supera, va al Concejo) |
| `repay` | `amount` |
| `sign_trade_agreement` | `partner` |

Valores de `kind` para `public_work`:

- `pavimento`, `parque`, `escuela`, `hospital`, `comisaria`, `prevencion`
- `iluminacion`, `defensa_inundaciones`, `centro_cultural`, `reparaciones`
- `vivienda_social` (la construye el Estado en lotes libres)
- `parque_industrial`, `urbanizacion` (formaliza asentamientos)

**Política y campaña:**

| `type` | Parámetros |
|---|---|
| `negotiate` | `party`, `offer` (`obras`, `cargos`, `moderar`, `coalicion`), `bill_id` opcional |
| `make_promise` | `promise`, por ejemplo `reducir_delito`, `bajar_desempleo`, `no_subir_impuestos`, `mejorar_educacion`, `construir_viviendas`, `nueva_linea`, `bajar_tarifas`, `presupuesto_equilibrado`, `ciudad_verde` o `atraer_inversion` |
| `campaign_spend` | `amount` |
| `campaign_focus` | `target` (clase o distrito) |
| `cooperate`, `confront`, `request_funds` | `leader`: `governor` o `president` |

**Régimen:**

| `type` | Efecto |
|---|---|
| `declare_emergency` | `months`: gobierno por decreto con costo institucional. |
| `self_coup` | Intenta establecer una dictadura. Puede salir bien o terminar la partida. Las probabilidades dependen de la seguridad, la aprobación, la independencia judicial y la prensa. |
| `restore_democracy` | Restablece la democracia y convoca elecciones en 6 meses. |

**Decisiones:** `{"type": "decide", "decision_id": id, "option": "..."}`.

## Decisiones (`decision_required`, `get_pending_decisions()`)

```gdscript
{"id": 4, "kind": "protesta", "title": "...", "text": "...",
 "options": [{"id": "negociar", "label": "Negociar"}, ...], "default": "ignorar",
 "expires": 37, "data": {...}}
```

Si el jugador no responde antes de `expires`, se aplica `default`. Valores de `kind`:

- `soborno`: `aceptar`, `rechazar`, `denunciar`
- `protesta`: `negociar`, `conceder`, `reprimir`, `ignorar`
- `huelga`: `negociar`, `esperar`, `descontar`
- `inundacion`, `epidemia`, `conflicto_sindical`, `crisis_inseguridad` y `toma_de_tierras`: cada una trae sus propias opciones

## Modelo

- **Población:** 9 grupos por distrito, de 3 clases por 3 edades. Cada grupo
  tiene educación, ingreso, empleo, ideología económica y social, necesidades,
  felicidad y consumo, y migra dentro de la ciudad o hacia afuera. Cada grupo
  pondera distinto educación, salud, seguridad, vivienda, transporte, ambiente,
  cultura, libertad y economía, y por eso reacciona distinto a las mismas
  políticas.
- **Economía:** 5 sectores privados (comercio, servicios, industria, logística
  y turismo), con márgenes que dependen de impuestos, salarios, accesibilidad,
  delito, demanda local, exportaciones y regulación.
  - El empleo lo determina la demanda: la oferta ociosa deja locales vacíos en vez de crear puestos.
  - Las quiebras surgen cuando los márgenes se vuelven negativos.
  - Hay inflación nacional y local, y los salarios se indexan con rezago y se recuperan hacia la productividad.
  - Otras variables: tasas, tipo de cambio, turismo, confianza empresarial y fuga de capitales.
- **Modelos económicos:** del `privatizacion_total` al `comunismo`. Cada uno tiene
  ventajas y costos que surgen de la simulación, sin sesgo prefijado.
  - El comunismo garantiza empleo y baja la desigualdad, pero tiene menor productividad, escasez y presión fiscal.
  - La privatización aumenta la inversión y el valor del suelo, pero también la desigualdad y el descontento.
- **Mercado inmobiliario:** inversores autónomos evalúan sitios. Pueden ser lotes
  vacíos, abandonados, deteriorados, o edificios bajos que compran y juntan en
  lotes contiguos. Construyen si la rentabilidad supera su tasa mínima.
  - La rentabilidad depende del precio del suelo, la demanda, la accesibilidad, la seguridad, los impuestos, la infraestructura, el riesgo político, la ocupación del sector y el tamaño del proyecto.
  - La capacidad de la construcción está limitada.
  - Hay sentimiento especulativo con burbujas y crisis, especulación con tierra vacante, alquileres con control opcional, gentrificación, deterioro, abandono y recuperación.
- **Servicios:** 16 ministerios con presupuesto, calidad, participación privada,
  cobertura por clase y huelgas.
- **Transporte:** grafo de distritos con tiempos en auto y transporte público,
  congestión, elección de modo, peajes, tarifas, nuevas líneas y accesibilidad
  al empleo. Afecta el empleo, los márgenes, el valor del suelo y la migración.
- **Presupuesto:** impuestos con evasión creciente, transferencias según la
  relación con el gobernador y el presidente, deuda, calificación, intereses y
  límite de crédito. Sin crédito hay ajuste forzado, que provoca huelgas.
- **Política:**
  - Aprobación por grupo, clase y distrito, con partidos y oposición.
  - Concejo con D'Hondt, renovaciones parciales y negociación de leyes y presupuesto.
  - Corrupción y escándalos, protestas y huelgas generales.
  - Elecciones con campaña, promesas, encuestas y balotaje.
  - Relación con el gobernador y el presidente.
  - Emergencia, dictadura con resistencia e intervención federal, y juicio político.
- **Eventos:** recesión, crisis inmobiliaria, inundación, corte eléctrico,
  inversión internacional, epidemia, conflicto sindical, crisis de inseguridad,
  auge turístico, fuga de capitales, toma de tierras, incendio y ola de calor.
  La probabilidad de cada uno sale de las condiciones de la ciudad: por ejemplo,
  inundaciones si no hay obras de defensa y la infraestructura se deteriora, o
  inseguridad si hay desempleo juvenil.

## Guardar y cargar

```gdscript
sim.save_game("user://partida.save")   # FileAccess.store_var del estado completo
sim.load_game("user://partida.save")   # OK / ERR_FILE_NOT_FOUND / ERR_INVALID_DATA
var data = sim.to_save_data()          # Dictionary, para incluirlo en otro archivo
sim.from_save_data(data)
sim.state_hash()                       # SHA-256 del estado, para verificar determinismo
```

El estado es un `Dictionary` de datos planos: no contiene nodos ni recursos.

## Integración con el prototipo actual

`city.gd` y `main.gd` no se modificaron. Para que el prototipo use el motor nuevo:

1. En `main.gd`, reemplazar
   `const City = preload("res://city.gd")` por
   `const City = preload("res://simulation/adapters/legacy_city_adapter.gd")`.
2. El adaptador expone `b`, `health`, `growth`, `jobs`, `built`, `lines`,
   `deals`, `cash`, `q`, `mode`, `dictatorship`, `conflict`, `news`, `NAMES`,
   `JOB`, `COST`, `TIME` y `MODES`, además de `income()`, `score()`,
   `ending()`, `available()`, `start()`, `connect_bus()` y `advance()`.
   `advance()` avanza 3 meses.
3. Los cambios que `main.gd` hace directo sobre `mode`, `cash`,
   `dictatorship` y `deals` se traducen a acciones del motor en el próximo
   `advance()`.
4. Guardado: `main.gd` guarda solo los campos heredados. Para guardar el motor
   completo, usar `city.save_engine(path)` y `city.load_engine(path)`.
5. Para el mapa nuevo, conectar `city.engine.district_updated` y las demás
   señales.

## Panel del intendente (`mayor_ui/`)

Interfaz de gobierno lista para usar, armada por código: no tiene escenas,
recursos `.tres` ni imágenes, y no toca los archivos de Codex. Solo lee del
motor (`get_city_summary`, `get_district_snapshots`, `get_history`) y le manda
acciones con `apply_action`. Se actualiza una vez por mes simulado o después
de cada acción.

| Archivo | Qué es |
|---|---|
| `mayor_ui/mayor_panel.gd` | El panel (`Control` de pantalla completa). |
| `mayor_ui/district_map.gd` | Minimapa esquemático de distritos, coloreado por indicador. |
| `mayor_ui/sparkline.gd` | Mini gráfico de tendencia. |
| `mayor_ui/ui_theme.gd` | Paleta y `Theme` oscuro. |
| `mayor_ui/demo.gd` | Demo independiente. |

Probarlo solo:

```bash
godot --path . --script mayor_ui/demo.gd -- buenos_aires 7
```

Montarlo sobre el mapa de Codex:

```gdscript
var panel = preload("res://mayor_ui/mayor_panel.gd").new()
panel.show_minimap = false     # el mapa lo dibuja la escena de Codex
add_child(panel)               # dentro de un CanvasLayer, encima del mapa
panel.start_game("buenos_aires", 1234)
# o, si la escena ya tiene un motor: panel.attach(engine)
# si la escena ya avanza el tiempo: panel.drive_time = false
```

Integración con el mapa:

- `panel.select_district(id)`: el mapa de Codex avisa al panel qué distrito tocó el jugador.
- La señal `district_selected(id)` avisa al mapa qué distrito eligió el jugador en el panel.
- La señal `action_applied(action, result)` permite animar las obras, líneas y leyes en el mapa.

Contenido:

- **Barra superior:** caja, saldo, deuda, aprobación, desempleo, inflación y régimen; tiempo (pausa, x1, x2, x4, +1 mes); menú Partida (nueva partida por ciudad, guardar, cargar); botón para ocultar el panel.
- **Columna izquierda:** decisiones pendientes con sus opciones, y noticias.
- **Resumen:** 10 indicadores con tendencia de los últimos 36 meses, aprobación por clase y datos de la ciudad.
- **Presupuesto:** ingresos y gastos desglosados, calificación, margen de deuda, impuestos, toma y pago de deuda, indexación.
- **Ministerios:** los 16, con calidad, presupuesto, participación privada y huelgas; editor de presupuesto y de privatización.
- **Política:** Concejo (bancas e intención de voto), proyectos de ley, negociación con partidos, gobernación y presidencia, campaña y promesas, transparencia, enfoque policial y régimen (emergencia, reelección, autogolpe).
- **Obras:** obra pública por distrito con costo estimado, obras en curso, nueva línea de transporte con paradas en orden, tarifa, peaje y tarifa social.
- **Distritos:** ranking por indicador, ficha del distrito y zonificación.
- **Economía:** los 6 modelos económicos con sus costos y beneficios, alquileres, regulación, impuesto a baldíos, control de precios, acuerdos comerciales y expropiación.

Los botones de las medidas que requieren ley dicen "Enviar al Concejo" en
democracia con Concejo, y "Decretar" en emergencia, en dictadura o con
instituciones simplificadas.

Teclas: barra espaciadora (pausa / continuar), `N` (avanzar un mes), `P` (mostrar u ocultar el panel).

## Exportación

Las ciudades son archivos `.json` dentro de `simulation/data/cities/`. Al
exportar, agregar `*.json` al filtro de recursos no importados del preset de
exportación (`Resources → Filters to export non-resource files`). Si no, el
juego exportado no encuentra las ciudades.

## Pruebas

```bash
godot --headless --path . --script tests/simulation/run_all.gd
godot --headless --path . --script tests/simulation/run_all.gd -- balance   # filtra por archivo
```

| Archivo | Qué prueba |
|---|---|
| `test_determinism.gd` | Misma semilla da el mismo estado; no depende del RNG global. |
| `test_api.gd` | Claves del payload de distrito, señales y `lot_id` únicos en todas las ciudades. |
| `test_save_load.gd` | Guardar, cargar y continuar da exactamente la misma partida. |
| `test_actions.gd` | Leyes en el Concejo, obras, decisiones, acciones inválidas y una línea de subte nueva. |
| `test_politics.gd` | Elecciones, bancas, límite de mandatos, autogolpe y escándalos. |
| `test_real_estate.gd` | Abandono por desinversión, inversores que juntan lotes, valorización por obras. |
| `test_legacy_adapter.gd` | Interfaz compatible con `city.gd`. |
| `test_balance_10y.gd` | 10 años sin intervención en las 5 ciudades con 3 semillas, y 10 años con cada modelo económico: sin NaN y en rangos plausibles. |
| `test_divergence.gd` | Dos estrategias opuestas, misma ciudad y semilla: ciudades distintas después de 10 años. |
| `test_performance.gd` | Costo por mes y tamaño de la partida guardada. |
| `test_mayor_ui.gd` | El panel muestra los datos del motor y sus controles generan acciones (obras, líneas, leyes, decisiones, guardado). |

## Ampliar

- **Nueva ciudad:** copiar un JSON de `simulation/data/cities/` y ajustar los
  distritos (`pop`, `cls`, `mix`, `density`, `jobs`, `edu`, `crime`, `lv`,
  `cond`, `infra`, `flood`, `tourism`, `zoning`, `pos`, `nb`), el presupuesto y
  las instituciones. La calibración inicial se hace sola: con la ciudad sin
  tocar, el estado inicial está en equilibrio.
- **Nueva acción:** agregarla en `actions.gd` (`execute`). Si debe pasar por el
  Concejo, agregarla también en `Catalog.LAW_ACTIONS` y en `law_direction`.
- **Nuevo evento:** agregarlo en `event_system.gd`, en `IDS`, `probability` y
  `trigger`.

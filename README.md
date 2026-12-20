# Cities AI · Gestión urbana

Simulador municipal isométrico para Godot 4.4.1 estándar, en español. No requiere .NET, complementos ni servicios externos.

## Jugar

1. Cloná el repositorio o descargá y descomprimí el ZIP.
2. En el administrador de proyectos de Godot elegí **Importar** y seleccioná `project.godot`.
3. Abrí el proyecto y presioná **F5**. El progreso se guarda automáticamente por ciudad en `user://cities_<código>_v2.save`.

Elegí Buenos Aires (48 barrios), São Paulo, Nueva York o CDMX (20 zonas por ciudad) en el selector superior. Usá los carteles verdes, el menú de barrios o Mapa y metro. La rueda acerca y el arrastre desplaza la vista.

Hacé clic en un barrio y elegí una obra. Pasá el cursor por los botones para consultar los efectos. El botón Vista urbana va alternando las capas de datos. Para conectar dos barrios elegí el origen, pulsá Nueva línea de bus y seleccioná el destino. Cada extremo gana 20 de transporte. La operación cuesta 1 M por trimestre.

## Cómo evoluciona la ciudad

Gestionás la ciudad. No elegís qué edificio levantar. Cada trimestre se cobra el saldo previsto, se entregan las obras y se simulan desgaste y desarrollo. Una grúa indica una obra activa. Se paga al contratar y los beneficios empiezan al terminar. Pueden trabajar varios barrios a la vez.

| Obra | Trimestres | Efecto |
|---|---:|---|
| Pavimento | 2 | +15 transporte y menor desgaste |
| Parque | 2 | −8 delito y menor desgaste, cuesta 1 M por trimestre |

| Escuela | 2 | +12 educación |
| Prevención | 1 | −10 delito |
| Reparaciones | 1 | +32 estado antes del desgaste |

Los barrios pierden 3 puntos de estado por trimestre, más si hay mucho delito. Por debajo de 40 aumenta la criminalidad y por debajo de 35 sufren la educación y el transporte. Aparecen baches y grietas. La media de educación, seguridad, transporte y estado determina el desarrollo. Alrededor de 50 se estabiliza. Es una simulación por reglas ficticias.

Probá dos partidas de 16 trimestres. En una dejá Ribera sin inversión. En la otra conectala con Centro, construí una escuela, pavimentá, agregá un parque y hacé reparaciones periódicas. Compará estado y desarrollo al cierre.

## Inversión autónoma

Vivienda, oficinas e industria son índices de actividad de 0 a 100. Las familias valoran seguridad, accesos, parques y empleo. Las oficinas priorizan educación y conectividad. La industria aprovecha los acuerdos comerciales, el transporte y los accesos logísticos. Las tasas municipales afectan a toda la ciudad. Bajarlas resta 6 M por trimestre frente al nivel medio y estimula la inversión. Subirlas tiene el efecto inverso. La actividad también modifica la recaudación.

Cada barrio evalúa una parcela cada tres trimestres. Con suficiente inversión puede iniciar hasta dos ampliaciones durante el mandato. Una grúa marca los dos trimestres de construcción. Al terminar cambia el edificio, crece el sector y aumenta la presión sobre el transporte. Si la inversión baja de 30 pueden cerrar ampliaciones. Las decisiones del sector se calculan por reglas. Conservá la vista de barrio para ver las transformaciones.

## Gobierno

La economía mixta suma 1 a educación y transporte. La privatización suma 3 en barrios con transporte de al menos 50 y resta 1 en el resto. El comunismo suma 4 a cada servicio inferior a 60. Los ingresos base respectivos son 17, 24 y 9 M. Cada pacto comercial aporta 6 M por trimestre y resta 1 de transporte en el sexto distrito del escenario.

En democracia necesitás 60% de aprobación al finalizar el trimestre 16. En dictadura las elecciones quedan suspendidas y el gobierno cuesta 3 M extra por trimestre. El conflicto arranca en 35 y aumenta si la aprobación baja de 55%. Si llega a 100, cae el gobierno. Una caja negativa termina cualquier partida.

## Pruebas

Desde la raíz, ejecutá `godot --headless --script test_city.gd --quit-after 3` y comprobá que aparezca `PASS`.

## Ambiente

El botón central del mapa alterna entre ciclo automático (96 segundos), día fijo y noche fija. El reloj es visual. Cada trimestre cambia la estación según el hemisferio. En Nueva York se cubren los techos de nieve en invierno. Las fábricas emiten humo y las obras levantan polvo.

El mapa 3D usa una malla fija por edificio terminado y agrupa vegetación y mobiliario mediante MultiMesh. La adaptación de NUAR usa la transición de luz de terreno.gd, el balanceo y la caída de hojas de hoja.gdshader y bocanadas simplificadas inspiradas en humo.gdshader. Las animaciones piden 24 redibujados por segundo y ninguno por temporizador al perder el foco.

## Cartografía y alcance

El mapa regional y las escenas de barrio son dos escalas de juego distintas. Las calles locales se simplificaron y compactaron para la vista 3D. Las parcelas, los edificios, los flujos de tránsito y las estadísticas son simulados. Las fachadas porteñas incluyen variantes inspiradas en Madrid y París. Las fábricas reúnen tres lotes contiguos.

Los mapas y geometrías de calles en `maps/` se basan en [© OpenStreetMap contributors](https://www.openstreetmap.org/copyright) mediante [OpenFreeMap](https://openfreemap.org/) y extractos de OSM. La base geográfica derivada se distribuye bajo [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Se incluyen los datos locales y las imágenes para jugar sin conexión.

Buenos Aires incorpora [límites barriales del GCBA](https://cdn.buenosaires.gob.ar/datosabiertos/datasets/ministerio-de-educacion/barrios/barrios.geojson), [trazas](https://cdn.buenosaires.gob.ar/datosabiertos/datasets/sbase/subte-estaciones/red_subte.geojson) y [estaciones de SBASE](https://cdn.buenosaires.gob.ar/datosabiertos/datasets/sbase/subte-estaciones/estaciones_de_subte.geojson). Las estaciones limítrofes se asignan a un solo barrio. Los recorridos de metro de las otras ciudades son ilustrativos. Las frecuencias son ficticias.

## Integración

`city.gd` conserva el estado y las reglas trimestrales. `main.gd` administra controles, guardado y selección de ciudad. `urban.gd` dibuja el barrio 3D y `overview.gd` el mapa general. Las filas de estado se indexan por la posición en `places` del JSON de cada ciudad. No se debe asumir un número fijo de barrios. Los índices de actividad y servicios van de 0 a 100 y el presupuesto se expresa en millones ficticios.

## Metro

Abrí Subte o Metro desde la vista del barrio. Cada botón de línea muestra sus barrios. Pasá el cursor por una estación de Buenos Aires para leer su nombre. Arrastrá el mapa o usá la rueda para cambiar la escala. Seleccioná dos barrios y revisá el costo y plazo antes de iniciar la obra. El tramo punteado se habilita en dos a cuatro trimestres y suma 25 puntos de transporte a cada extremo, hasta un máximo de 100. Los tramos nuevos se dibujan de forma esquemática y se guardan por ciudad.

Para verificar la continuidad de las calles y la construcción, ejecutá `godot --headless --script test_transit.gd --quit-after 3` y comprobá que aparezca PASS.

## Recorrer y gestionar

- La rueda controla el zoom. Arrastrá para recorrer el barrio y usá las señales verdes para ir a otro. El centro de cada escena tiene trazas adaptadas y la periferia se genera en cuadrícula. No es una réplica catastral ni una malla 3D continua entre barrios.
- En San Nicolás, Esquina clásica y Metrobús tienen cámaras propias. Usá Parque para visitar el espacio verde de cada barrio. En Palermo aparece el Planetario y en Recoleta la Floralis. Son interpretaciones simplificadas, no ubicaciones exactas.
- Un clic en un edificio abre su ficha. Los valores por unidad en USD, los estados de venta, los alquileres y la población son simulados. Las unidades nuevas permanecen inicialmente en manos del desarrollador. Los precios en gris son referencias para usos que no están presentes.
- Barrio muestra servicios y obras. Movilidad permite previsualizar y confirmar líneas de bus. Gobierno reúne impuestos, régimen y comercio. Vecinos ofrece mensajes ficticios generados por reglas. Policía enfoca la patrulla. Los eventos de calle son representaciones ambientales y no estadísticas reales.
- Indicadores muestra colores por barrio en Buenos Aires. Los mapas de variación requieren al menos un trimestre. Azul indica crecimiento superior al 1 %, verde un aumento menor, amarillo estabilidad y rojo caída. En delito el rojo identifica un índice de 55 o más. Las otras ciudades usan marcadores.
- El reloj avanza un trimestre cada 90 segundos con la ventana activa. Se puede pausar, acelerar a 4× o saltar al cierre. La pausa detiene el avance de las obras y la economía. El tránsito ambiental sigue animado. El desarrollo privado, las obras de edificación y el asfaltado avanzan gradualmente. La prevención es un programa, sin edificio nuevo.

La prueba `godot --headless --script test_gameplay.gd --quit-after 4` usa una sesión temporal sin guardado. Verifica reloj, pausa, construcción, pavimentación, locales, recuento de unidades y carga de manzanas.

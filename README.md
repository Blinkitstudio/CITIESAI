# Cities AI · Puerto Sur

Simulador municipal isométrico para Godot 4.4.1 estándar, en español. No requiere .NET, complementos ni servicios externos.

## Jugar

1. Cloná el repositorio o descargá y descomprimí el ZIP.
2. En el administrador de proyectos de Godot elegí **Importar** y seleccioná `project.godot`.
3. Abrí el proyecto y presioná **F5**. El progreso se guarda automáticamente en `user://puerto_sur_v1.save`.

Hacé clic en un barrio y elegí una obra. Pasá el cursor por los botones para consultar los efectos. El botón Vista urbana va alternando las capas de datos. Para conectar dos barrios elegí el origen, pulsá Nueva línea de bus y seleccioná el destino. Cada extremo gana 20 de transporte. La operación cuesta 1 M por trimestre.

## Cómo evoluciona la ciudad

Cada trimestre se cobra el saldo previsto, se entregan las obras y se simulan desgaste y desarrollo. Una grúa indica una obra activa. Se paga al contratar y los beneficios empiezan al terminar. Pueden trabajar varios barrios a la vez.

| Obra | Trimestres | Efecto |
|---|---:|---|
| Pavimento | 2 | +15 transporte y menor desgaste |
| Parque | 2 | −8 delito y menor desgaste, cuesta 1 M por trimestre |
| Viviendas | 3 | +1 M y +1 desarrollo por trimestre, −5 transporte y más desgaste |
| Escuela | 2 | +12 educación |
| Prevención | 1 | −10 delito |
| Reparaciones | 1 | +32 estado antes del desgaste |

Los barrios pierden 3 puntos de estado por trimestre, más si hay mucho delito o viviendas nuevas. Por debajo de 40 aumenta la criminalidad y por debajo de 35 sufren la educación y el transporte. Aparecen baches y grietas. La media de educación, seguridad, transporte y estado determina si crece o baja la densidad. Alrededor de 50 se estabiliza. El mapa cambia la altura y cantidad de edificios y la vegetación. Es una simulación por reglas ficticias.

Probá dos partidas de 16 trimestres. En una dejá Ribera sin inversión. En la otra conectala con Centro, construí una escuela, pavimentá, agregá un parque y hacé reparaciones periódicas. Compará estado y desarrollo al cierre.

## Gobierno

La economía mixta suma 1 a educación y transporte. La privatización suma 3 en barrios con transporte de al menos 50 y resta 1 en el resto. El comunismo suma 4 a cada servicio inferior a 60. Los ingresos base respectivos son 17, 24 y 9 M. Cada pacto comercial aporta 6 M por trimestre y resta 1 de transporte en Puerto.

En democracia necesitás 60% de aprobación al finalizar el trimestre 16. En dictadura las elecciones quedan suspendidas y el gobierno cuesta 3 M extra por trimestre. El conflicto arranca en 35 y aumenta si la aprobación baja de 55%. Si llega a 100, cae el gobierno. Una caja negativa termina cualquier partida.

## Pruebas

Desde la raíz, ejecutá `godot --headless --script test_city.gd --quit-after 3` y comprobá que aparezca `PASS`.

## Ambiente

El botón central del mapa alterna entre ciclo automático (96 segundos), día fijo y noche fija. El reloj es visual. Cada trimestre cambia la estación siguiendo el calendario austral. En invierno se cubren los techos y se encienden las chimeneas residenciales. Puerto emite humo todo el año y las obras levantan polvo.

La adaptación 2D de NUAR usa la transición de luz de terreno.gd, el balanceo y la caída de hojas de hoja.gdshader y bocanadas simplificadas inspiradas en humo.gdshader. Las animaciones piden 12 redibujados por segundo, 24 con colectivos y ninguno por temporizador al perder el foco.

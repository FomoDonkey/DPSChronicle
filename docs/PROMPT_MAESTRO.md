# PROMPT MAESTRO — DPS Chronicle (WoW: Forever) · v4 (final de la fase de diseño)

> **Nombre: DPS Chronicle** (antes «Warscribe», renombrado el 28-11-2026 para que se encuentre buscando «dps», «damage meter» o «healing meter»; título en CurseForge: «DPS Chronicle - Damage & Healing Meter [Forever]»).

> Documento rector. Cualquier persona o IA que trabaje en DPS Chronicle **lo lee entero antes de tocar código** y lo sigue. Si algo de aquí choca con la realidad del juego, se corrige este documento primero y el código después. Las fuentes de cada afirmación técnica están en `research/` (`secret_values.md`, `competition.md` y `api_checks.md`).

> **Leyenda de certeza:** [DOC] = documentación de la rama `forever` · [INF] = inferencia · [P#] = se decide con la prueba en el juego n.º # (§11). Nada de este documento está probado en el cliente todavía.

---

## 0. Reglas innegociables

1. **Verdad antes que velocidad.** Nada «funciona» hasta verlo funcionar en el cliente real de Forever. Los tests offline validan lógica, no integración. Si no se ha probado en el juego, se dice «no verificado en el juego».
2. **Ninguna API sin comprobar** en la rama `forever` de `Gethe/wow-ui-source` (`Interface/AddOns/Blizzard_APIDocumentationGenerated/`). Cada comprobación va a §10.7.
3. **Toda llamada al juego pasa por `Core/API.lua`.** Detecta si la función existe, devuelve `nil` en vez de romper y nunca opera con un valor que pueda ser secreto.
4. **Cortafuegos de secretos (§10.2).**
   - Un dato posiblemente secreto solo viaja de la API a `UI/SecretSink.lua`.
   - Fuera de ahí, todo valor de la API se lee con `Secret.read(v)`, que devuelve `nil` si es secreto.
5. **La lógica pura (`Logic/`) no toca el juego.** Recibe instantáneas *asentadas* (sin secretos, comprobado) y devuelve resultados. Tests: `uv run --with lupa python tests/run.py`.
6. **Cero errores Lua visibles y cero «acciones bloqueadas».** Es la promesa pública n.º 1.
   - Cada manejador va envuelto. El error se guarda (50 entradas únicas como máximo, con recuento) y se ve como un punto en la cabecera.
   - Se registran `ADDON_ACTION_BLOCKED/FORBIDDEN` cuyo origen sea DPS Chronicle.
   - La batería offline **falla** si queda algún error registrado.
7. **Cero contaminación (taint).**
   - No se reemplaza ninguna función de Blizzard; tampoco `C_DamageMeter.ResetAllCombatSessions`.
   - Solo se usan `hooksecurefunc`, `HookScript` sobre marcos no protegidos y `MenuUtil`.
   - **Los datos en vivo nunca pasan por `GameTooltip`**: tienen su propio tooltip, para no contagiar secretos a otros addons.
8. **Cada cambio deja los tests en verde** y actualiza `CHANGELOG.md`.
9. **Diagnóstico primero.** Cada capacidad que depende del juego tiene su prueba en `/dps test` (§11), con el resultado guardado en `DPSChronicleDB.diagnostics`.
10. **Lo visual se verifica mirando**, a tamaño real y en el juego (§7.12). Está prohibido decir «se ve bien» sin haber mirado.

---

## 1. Visión

**DPS Chronicle convierte cada combate importante en una crónica que te ayuda a mejorar.**
- **Durante el combate:** un medidor bello y legible que dice con honestidad qué es exacto y qué es provisional, y una barra fantasma que te dice si vas por delante de tu récord.
- **Al cerrarse la pelea:** el *ritual del FINAL*. La tinta dorada «escribe» los datos verdaderos y sella el combate. Llega la *Crónica del combate*: por qué fue así, el daño que pudiste evitar, de qué moriste, cuánto le quedaba al jefe y si superaste tu marca.
- **Al acabar la mazmorra:** la *Crónica de la run*, digna de captura.

Promesa en una frase: *«No solo quién hizo más: por qué, y cómo hacerlo mejor.»*

### 1.1 Por qué existe (evidencia, 27-11-2026; `research/competition.md`)
- **Mismo dato para todos.** En Forever el registro de combate está cerrado a los addons: todos los medidores, Details! incluido, muestran `C_DamageMeter`. Un jugador lo resume así: *«details is just a skin for blizz's mediocre damage meter»*. **Se compite en experiencia, estabilidad y en lo que pasa después del combate.**
- **El líder tiene grietas.** Details! es el n.º 5 de Forever, pero:
  - sus fallos en Forever son casi todos errores de secretos (#1143, #1144, #1145, #1153, #1169, #1102);
  - arrastra costumbres de Retail;
  - tiene fama de «hinchado y confuso».
- **Nadie tiene tracción:** Recount Revived tiene 152K descargas y Forever Meter 53K. Las ideas del «por qué» (Tomo, Forever DPS Meter) se quedan en 5–10K.
- **Lo más pedido:**
  - saber *por qué*;
  - amenaza integrada;
  - nombres sin apellido;
  - ocultar el medidor fuera de instancias;
  - segmentos solo de jefes;
  - que nada salga al chat;
  - legibilidad.
- **Cultura antimedidores fuerte en Forever.** El ángulo «mejorar sin señalar» está libre.
- **Contenido de hoy:** leveling, mazmorras de nivel 60, mundo abierto y JcJ. No hay M+ y las bandas aún no tienen fecha. **La experiencia en solitario es la más frecuente.**

---

## 2. Usuarios y escenarios

| Usuario | Situación | Lo que necesita |
|---|---|---|
| **Ana, DPS** (principal) | Mazmorras de nivel 60 | Su daño en vivo y si va por delante de su récord; al acabar cada jefe, qué mejorar |
| **Bruno, sanador** | Cura en grupo | Sanación y dispels; ver el daño evitable del grupo como dato (la métrica), sin juicios |
| **Krag, tanque** | Abre las peleas | Quién del grupo está cerca de quitarle el aggro; daño recibido; muertes con su causa |
| **Lía, líder** | Organiza la run | Crónica de la run: jefes, intentos, cuánto le quedaba al jefe y muertes, sin humillar |
| **Teo, «sin medidores»** | Le molesta el postureo | «Solo yo»: su ritmo frente a su récord y nada más |
| **Sara, en solitario** | Misiones y élites | Que no estorbe: una pastilla discreta que se abre solo cuando importa |
| **Rocío, JcJ** | Campos de batalla | Una sesión por partida; nada de tarjetas a mitad |
| **Pablo, fiel a Details!** | No quiere desinstalar nada | Modo compañero: crónicas, récords y amenaza junto a Details! |

---

## 3. Principios de producto (en orden de prioridad)

1. **Estable.** Ni un error Lua. Si un dato no se puede leer se dice; nunca se rompe.
2. **Honesto.**
   - El chip de estado nunca miente.
   - No se promete lo imposible y ningún consejo inventa lo que «habría pasado».
3. **Bello y legible**, con un momento estrella propio (el ritual del FINAL).
4. **Funciona solo.** Valores por defecto sensatos (§6.3), presets por rol y nada que configurar.
5. **Por qué, no quién.**
   - Las **crónicas, los consejos y los informes** hablan de ti; de los demás, solo lo positivo.
   - Las **métricas** del medidor son datos neutros, sin premios visuales a lo malo.
6. **Silencio por defecto.** Nada sale al chat sin un clic y ninguna tarjeta aparece a mitad de pelea.
7. **Nativo de Forever.** Nombre de pila, sin vocabulario de Retail y estética de Forever.
8. **Accesible.** Nunca solo color; texto escalable, teclado y voz opcional (§8).
9. **Ligero.** Por eventos, con refresco limitado y cifras medidas (§9.6).
10. **Progresivo.** Lo básico a la vista y lo avanzado tras «Más opciones».

---

## 4. Qué da el juego (la verdad de la que partimos)

### 4.1 Fuente: `C_DamageMeter` [DOC, build 1.60.1.71139]
| Métrica (`Enum.DamageMeterType`) | Nota |
|---|---|
| DamageDone / Dps | Mismas fuentes. Solo se captura DamageDone. El significado de «por segundo» se aclara en [P18] |
| HealingDone / Hps | Solo se captura HealingDone |
| Absorbs | **El menú de Blizzard en Forever no lo ofrece**; se muestra solo si [P15] |
| DamageTaken, AvoidableDamageTaken | El juego avisa cuando «el evitable no está activo» [P16] |
| EnemyDamageTaken | Las fuentes son enemigos (`sourceCreatureID`, `classification`) |
| Interrupts, Dispels | Recuentos, sin «por segundo» |
| Deaths | Sin cantidad. Trae `deathTimeSeconds` (−1 en Overall), `deathRecapID` y un orden propio |

- **Sesiones:** `Current`, `Overall`, `Expired` [P2] y las anteriores por ID (`GetAvailableCombatSessions` → `sessionID`, `name`, `durationSeconds` *nilable*).
- **Secreto por campo de fuente:**
  - nunca: `classFilename`, `isLocalPlayer`, `deathRecapID`, `classification`;
  - condicional: `name`, `sourceGUID` (pueden seguir secretos fuera de combate);
  - siempre: `specIconID` (no se usa);
  - en combate: el resto.
- **Hechizo:**
  - `spellID`, `totalAmount`, `amountPerSecond`, `creatureName` (mascota o guardián dentro del dueño [P21]), `overkillAmount`, `isAvoidable` e `isDeadly` (estos dos son **booleanos posiblemente secretos**);
  - `combatSpellDetails` es **una sola estructura**: «la otra unidad» (en daño recibido, el atacante);
  - **no hay desglose por objetivo** del daño o la cura hechos.
- **Eventos (no secretos):** `DAMAGE_METER_COMBAT_SESSION_UPDATED(type, sessionID)` (Overall llega con 0), `DAMAGE_METER_CURRENT_SESSION_UPDATED` y `DAMAGE_METER_RESET`.
- **Duración:** `GetSessionDurationSeconds(type)` **no es secreto**: alimenta el cronómetro y la barra fantasma.
- **Muertes:** `OpenDeathRecapUI(id)` y `C_DeathRecap.GetRecapEvents/GetRecapMaxHealth/HasRecapEvents`. No están marcadas como secretas, pero se protegen igual.
- **Visibilidad:** los datos fluyen con `damageMeterEnabled = 0` según Details! y Skada [INF, P1].
- **Rangos de hechizo:** Forever tiene rangos (el libro tiene la opción «todos los rangos») [DOC], así que un mismo hechizo tiene varios spellID [P7]. **La clave de un hechizo es su nombre normalizado**, con la lista de spellID debajo.

### 4.2 Otras fuentes [DOC; `research/api_checks.md`]
- **Tus lanzamientos:**
  - `UNIT_SPELLCAST_START/STOP/SUCCEEDED/CHANNEL_START/CHANNEL_STOP` **no son secretos para el jugador ni su mascota**, salvo hechizos marcados uno a uno.
  - Siempre se registra el momento. El spellID solo si `Secret.read` lo deja.
- **Amenaza:**
  - `UnitDetailedThreatSituation(unidad, enemigo)` (*MayReturnNothing*): legible contra enemigos que no son jefe y **secreta contra jefes, pero dibujable**.
  - `UnitThreatSituation` con el jugador o un aliado frente a un jefe: «generalmente no secreto».
- **Encuentros [P8]:**
  - `ENCOUNTER_START(encounterID, name, difficultyID, groupSize)`;
  - `ENCOUNTER_END(…, success, encounterUnitStatus)`, donde `encounterUnitStatus` trae `{creatureID, creatureName, remainingHealthPercent}` de cada jefe;
  - `BOSS_KILL`.
- **Restricciones:**
  - `ADDON_RESTRICTION_STATE_CHANGED(type, state)` y `C_RestrictedActions.IsAddOnRestrictionActive(Enum.AddOnRestrictionType.Combat)`.
  - Durante el despacho de ese evento, `IsAddOnRestrictionActive` siempre devuelve falso: se usa el `state` de la carga útil.
  - En el estado `Activating` las lecturas **todavía** son legibles.
- **JcJ:** `PVP_MATCH_COMPLETE(winner, duration)` [P20].

### 4.3 Máquina de estados ★ (el corazón; v4 tras la revisión dirigida)

**Señales**
- **`R`** (restricción de combate inactiva):
  - dentro de `ADDON_RESTRICTION_STATE_CHANGED`, `R` sale **solo** de la carga útil (`state ≠ Active`);
  - en el resto de casos, `not IsAddOnRestrictionActive(Combat)`.
  - `R` no garantiza que la lectura ya sea legible (hay retraso [P4]). Cada lectura comprueba `issecretvalue(totalAmount)` y que la lista no esté vacía; si falla, se descarta y se reintenta.
- **`epoch`** (persistente) sube con `DAMAGE_METER_RESET` y con el primer inicio de sesión (`isInitialLogin`), no con `/reload`.
- **`seen[epoch]`** es el conjunto persistente de ID de sesión vistos. **No se supone que los ID crezcan.**
- **Estado por `(epoch, id)`:** `{primerEvento, ultimoEvento, estado = abierta|cerrada|capturada, revocaciones}`.
- **`S`** solo apunta a la sesión Current (puede estar vacío: ∅).

**Eventos**
| Evento | Acción |
|---|---|
| `DAMAGE_METER_COMBAT_SESSION_UPDATED(tipo, id)` con id = 0 | Overall: no toca `S` |
| …con id ∉ `seen` | Current nueva: `Cerrar(S)`, `S := id` y se añade a `seen` |
| …con id = `S` | `ultimoEvento[S] = ahora` |
| …con id ∈ `seen`, ≠ `S` | Cola tardía de *esa* sesión: `ultimoEvento[id] = ahora`; si estaba capturada, **recaptura silenciosa** |
| `DAMAGE_METER_CURRENT_SESSION_UPDATED` | `Cerrar(S)` y `S := ∅`. `S` se resuelve con `GetAvailableCombatSessions` (el único ID que no está en `seen`) o con el primer evento |
| `DAMAGE_METER_RESET` | `epoch++`. Los trabajos de la época vieja se vuelven definitivos (PARCIAL si la prioridad 1 estaba completa; si no, «no guardado»). `S := ∅`. Nunca se lee por ID una época que no es la actual |

**Cierre de una sesión:** `Cerrar(S) ⇐ ID nuevo visto ∨ (R ∧ silencio(S) ≥ Q_ef)`.

**Q y Q_ef**
- **Q base:** 4 s hasta tener ≥ 20 intervalos medidos en combate (en fotogramas distintos, sin contar huecos de más de 10 s). Después, Q = clamp(3 × la mediana, 2 s, 6 s). Se guarda.
- **Bajan Q_ef a 1 s** (nunca cierran por sí solas): `ENCOUNTER_END`, una duración congelada o un `durationSeconds` que deja de ser nulo, o la sesión `Expired` [P2].
- **La alargan:** en un grupo de ≤ 5 dentro de la misma instancia, un miembro aún en combate, como mucho hasta 30 s. Nunca después de `ENCOUNTER_END`.
- **Cada revocación** duplica Q_ef, como mucho hasta 30 s.
- **Latidos:** si P5 muestra eventos periódicos fuera de combate, «silencio» pasa a significar «totales de DamageDone, HealingDone y DamageTaken sin cambios con `R`», no «sin eventos».

**Combate (lo que se guarda y lo que se sella)**
- **Jefe:**
  - se abre con `ENCOUNTER_START`;
  - le pertenece toda sesión cuyo intervalo de eventos se solape con [START, END];
  - se cierra con `ENCOUNTER_END`. Si no llega: con un cambio de zona, otro START, o `R ∧ ¬UnitExists("boss1")` con todas sus sesiones cerradas durante 10 s (marca `endMissing`).
- **Trash o mundo:** una sesión = un combate.
- **FINAL es una propiedad del combate:** combate cerrado ∧ la prioridad 1 completa en todas sus sesiones. El ritual suena **una vez por combate**. Las recapturas posteriores son silenciosas (FINAL «actualizado»).
- **`tailMissing`** solo si la sesión desaparece o cambia la época antes de recapturar.

**Chip de la ventana en sesión Current** (gana la primera que encaje)
1. Medidor no disponible → **NO DISPONIBLE** (tooltip con el `failureReason`).
2. `S = ∅`:
   - ¬R → **VIVO** (lectura por tipo);
   - R → el último combate guardado como **FINAL** «anterior», o «Sin combates».
3. ¬R → **VIVO**.
4. Combate abierto ∧ (evento de `S` en el último segundo ∨ encuentro en curso) → **EXACTO**.
5. Combate sin sellar → **…** (asentando). Tras 10 s con `R` sin la prioridad 1 → **FINAL** «incompleto».
6. **FINAL**, con estas insignias posibles: «actualizado», «incompleto», «no guardado» y ojo tachado (nombres ocultos).

**Otros tipos de sesión**
- **Overall:** ¬R → **VIVO**; R → **EXACTO**. Nunca FINAL.
- **Por ID:**
  - si `(epoch, id)` es la `S` abierta → reglas de Current;
  - si se está capturando → **…**;
  - con copia guardada → **FINAL**, también en combate;
  - sin copia y ¬R → candado;
  - sin copia y la sesión ya no existe → «no guardado»;
  - de una época vieja → solo la copia guardada.
- **Virtual:** el chip de su entrada en peor estado.

**PARCIAL y PENDIENTE** son insignias del historial y las crónicas, nunca chips. Las crónicas y los récords se permiten con la prioridad 1 completa.

**Forma corta del chip:** icono + VIVO, EXACTO, … o FINAL. El texto largo va en el tooltip, y **un clic en el chip** abre un párrafo que explica el estado.

### 4.4 Captura (trabajos, trozos y conciliación)
1. **Siempre por ID:** `GetCombatSessionFromID(id, tipo)`.
2. **Cola de trabajos persistente** (`DPSChronicleCharDB.pending`): `{epoch, id, name, dur, prioridades hechas, pendientes}`. La prioridad 1 de **todos** los trabajos va antes que la 2 de cualquiera, y dentro de cada prioridad, el trabajo más reciente primero.
3. **Prioridades:**
   1. DamageDone, HealingDone, tus hechizos, Deaths y el resumen de muerte **solo del jugador local**;
   2. AvoidableDamageTaken, DamageTaken, Interrupts, Dispels y Absorbs [P15];
   3. EnemyDamageTaken y los hechizos de los demás.
4. **Un trozo = una llamada a la API.** Presupuesto de 2 ms por fotograma con `C_Timer.After(0)`, sin `OnUpdate`. Un trozo con `totalAmount` secreto o con la lista vacía se descarta y se reintenta. Si llega un evento de esa sesión durante la captura, se descartan sus trozos y se empieza de nuevo.
5. **Lectura en `Activating`** (`ADDON_RESTRICTION_STATE_CHANGED(Combat, Activating)`, todavía legible):
   - instantánea de la prioridad 1 de `S`, esté abierta o cerrada;
   - se para cuando el tiempo gastado más el coste estimado de la siguiente llamada pasen de 3 ms;
   - como mucho una vez por `S` y por segundo;
   - si después aparece un ID nuevo y no llegó ningún evento de `S` tras la instantánea, la instantánea **es** la captura.
6. **Nunca se pasa un GUID secreto** a `…SourceFromID/FromType`.
7. **Nombres ocultos:** se guardan como «ocultos» y se recapturan solo los nombres a los +5 s y a los +30 s.
8. **Primera captura vacía** a los 2 s → «no guardado».
9. **Conciliación** en `PLAYER_ENTERING_WORLD` (después de la lógica de la época) y otra vez con el primer `R`:
   - se recorre `GetAvailableCombatSessions` y se capturan las sesiones legibles que no estén guardadas;
   - la más nueva (o la de `durationSeconds` nulo) se adopta como `S` abierta.
   - **Identidad** = id ∧ nombre ∧ (duración anotada nula ∨ igual). Si un `(id, nombre)` guardado falta o ha cambiado al cargar o al cambiar de zona, se trata como un RESET.
10. **En `isInitialLogin`:** `epoch++` y los trabajos viejos se cierran sin leer la API, salvo que P2 demuestre que las sesiones sobreviven al cierre de sesión.
11. Una lectura vacía o `nil` nunca cuenta como cero.
12. Nunca se llama a `ResetAllCombatSessions` como reacción a nada.

### 4.5 Lo que NO existe en Forever y lo que hay en su lugar
| No existe | En su lugar |
|---|---|
| Aciertos, críticos, fallos y mín./máx. por hechizo | Tus lanzamientos y la media por lanzamiento «aprox.» en hechizos de golpe directo [P7] |
| Sobresanación y sanación recibida | Sanación hecha, dispels y escudos [P15] |
| Auras y actividad de los demás, CC roto, recursos | **Tu** tiempo ocupado, sacado de tus lanzamientos (fase 2) |
| Gráficas de combate de los demás | Tu ritmo frente a tu récord (barra fantasma) y tendencias entre victorias |
| Desglose por objetivo de lo hecho | Enemigos: quién pegó a cada enemigo, desde EnemyDamageTaken (fase 2) |

Para el análisis profundo: `/combatlog` más una herramienta externa. Se explica en la ayuda.

---

## 5. Funcionalidades (con criterios de aceptación)
Cada función lleva su fase: **[F1]** = primera beta pública, **[F2]**, **[F3]** y **[F4]** (§13).

### 5.1 El Medidor [F1] ★
**Ventanas**
- 1 por defecto; hasta 2 en F1 (4 en F3).
- Cada ventana tiene **métrica**, **sesión** y **visibilidad** propias. Tema, fuentes y crónicas son globales.

**Fila** (anatomía en §7.6)
- Rango, icono de clase, nombre y valor principal y secundario.
- La barra llena relativa al primero: `SetMinMaxValues(0, maxAmount, interp)` + `SetValue(v, interp)`. Las dos llamadas con interpolación, para que no tiemble.
- Si en ese índice cambia el dueño (cambia `classFilename` o `isLocalPlayer`), esa fila salta sin interpolar.

**Cuota del total en vivo** ★
- Un hilo de 2 px dentro de la fila: `SetMinMaxValues(0, session.totalAmount)` + `SetValue(fuente.totalAmount)`.
- Es la proporción visual del total aunque el % en texto no se pueda calcular. En FINAL aparece además el %.

**Tu fila**
- Siempre distinguida (`isLocalPlayer`): filete de 3 px y halo cálido.
- Si quedas fuera de las filas visibles, se fija abajo.

**Barra fantasma de ritmo** ★ (tu fila y la pastilla de solitario, si hay récord en este encuentro)
- Esperado(t) = DPS del récord × `GetSessionDurationSeconds(Current)` (no secreto).
- Se dibuja con `SetMinMaxValues(0, 2 × esperado)` + `SetValue(tuTotalSecreto)` y una marca dorada fija al 50 %. Si el relleno pasa la marca, vas por delante de tu récord.
- **Nunca se lee el secreto.** Empieza a los 10 s; en el tooltip: «ritmo medio de tu récord».

**Cabecera**
- Métrica · sesión · cronómetro (`GetSessionDurationSeconds`, mientras S esté abierta, aunque estés muerto) · chip (§4.3).

**Pie:** total del grupo; en FINAL, también el DPS o el HPS del grupo.

**Interacción**
- **Clic en la métrica o en la sesión de la cabecera:** su menú (`MenuUtil`). Arrastrar solo desde la zona vacía de la cabecera o tras moverse 4 px.
- **Clic en una fila:**
  - en FINAL, el desglose (§5.4);
  - en combate, **tu fila** abre *Mis hechizos en vivo*;
  - la de otro queda en cola, con una insignia en la cabecera («se abrirá al terminar»). Caduca a los 20 s o al empezar otro combate.
- **Clic derecho:** menú de la ventana. **Rueda:** desplazar. **Mayús+rueda:** cambiar de métrica.
- **Bloquear** y **atravesar con el ratón**. Se escapa con Alt al pasar el ratón, con el atajo de teclado o con `/dps unlock`.

**Tooltips**
- **En vivo:** marco propio (no `GameTooltip`), con nombre y valores por `SecretSink`, y «Detalles al terminar».
- **En FINAL:** los 3 hechizos principales con su % (aquí ya se puede usar `GameTooltip`).

**Criterios de aceptación**
- [ ] Cero errores y cero acciones bloqueadas en 10 min de combate continuo con 5 fuentes (y con 40 en Alterac o con el simulador).
- [ ] El chip nunca miente (§4.3): ni FINAL mientras lleguen eventos de S, ni VIVO con `R` durante más de 1 s, ni EXACTO en una sesión cerrada.
- [ ] Refresco ≤ 0,3 ms con 5 fuentes y ≤ 1,5 ms con 40, **incluida la llamada a la API**. Solo se refrescan las filas visibles y tu fila fijada.
- [ ] Posición, tamaño y bloqueo se guardan por personaje.

### 5.2 Presentación por métrica (obligatoria) [F1]
| Métrica | Principal | Secundario | Orden | Medallas | Color de fila | Clic (FINAL) | Vacío |
|---|---|---|---|---|---|---|---|
| Daño hecho | total | DPS | juego | opcional | clase | Desglose | «Aún no hay daño» |
| DPS | DPS | total | juego | opcional | clase | Desglose | — |
| Sanación | total | HPS | juego | opcional | clase | Desglose | «Aún no hay sanación» |
| HPS | HPS | total | juego | opcional | clase | Desglose | — |
| Escudos [P15] | total | por seg. | juego | opcional | clase | Desglose | «Sin escudos registrados» |
| Daño recibido | total | por seg. | juego | no | clase | Atacantes | «Nadie ha recibido daño» |
| Daño evitable | total | % de tu vida (solo tu fila, FINAL) | juego | no | clase + icono evitable | Atacantes | «Nadie ha recibido daño evitable (o el juego no lo marca aquí)» |
| Daño a enemigos | total | % (FINAL) | juego | no | pizarra + insignia (élite, jefe, raro) | Quién le pegó (F2) | «Sin enemigos» |
| Interrupciones | recuento | — | juego | opcional | clase | Hechizos | «Nadie ha interrumpido nada» |
| Dispels | recuento | — | juego | opcional | clase | Hechizos | «Nadie ha disipado nada» |
| Muertes | tiempo: «—» en vivo, m:ss en FINAL | causa (FINAL) | juego en vivo; por tiempo en FINAL | no | clase | Resumen de muerte | «Nadie ha muerto» |

- Las medallas están **desactivadas por defecto**, solo en métricas «más es mejor» y solo con barras de ≥ 22 px.
- Las muertes son la única excepción a «el mismo formato en los dos estados»: en vivo no hay forma segura de formatear un tiempo secreto.

### 5.3 Sesiones
- **[F1] Del juego:**
  - Actual (por defecto; fuera de combate enseña la última pelea);
  - General;
  - anteriores por ID (nombre, duración e icono de jefe).
- **[F1] Solo jefes** (de la instancia actual): suma de nuestras capturas de jefes desde que entraste en la instancia.
- **[F2] Esta run** y **Trash desde el último jefe**:
  - fuente principal: la diferencia de Overall (lectura de Overall al empezar la run y ahora, por clave de fuente), exacta si no hubo reinicio;
  - respaldo: la suma de capturas;
  - con `damageMeterResetOnNewInstance = 1`, Overall **ya es** la run.
- **[F3] Esta partida** (JcJ): diferencia de Overall entre el inicio y `PVP_MATCH_COMPLETE`.
- **Botón «Reiniciar datos del juego»:** pide confirmación y explica que borra también los datos de Blizzard y de otros medidores.

**Criterio de aceptación:** un `DAMAGE_METER_RESET` no altera las sesiones virtuales ni el historial.

### 5.4 Desglose
**[F1] Mis hechizos en vivo**
- `GetCombatSessionSourceFromType(Current, tipo, UnitGUID("player"))`. El GUID propio no es secreto [P17].
- Orden del juego, barras y cifras abreviadas e icono (`C_Spell.GetSpellTexture`; con un ID secreto devuelve un fileID secreto).
- Las insignias evitable y mortal también en vivo: `insignia:SetAlphaFromBoolean(spell.isAvoidable, …)` [P3b: escala del alfa].
- Sin %.
- Lo usa quien pega al muñeco de entrenamiento.

**[F1] Desglose asentado** (desde cualquier fila en FINAL)
1. **Hechizos:**
   - agrupados por nombre (los rangos van en subfilas) y por `creatureName` (mascotas y guardianes);
   - total, %, por segundo y sobrecoste;
   - barra apilada de reparto;
   - insignias evitable y mortal;
   - para ti, lanzamientos y media por lanzamiento «aprox.».
2. **Atacantes** (daño recibido o evitable): quién te pegó y con qué.

**[F2]**
- **Enemigos:** quién pegó a cada enemigo y a qué enemigos pegó cada jugador.
- **Comparar:** frente a otro jugador o frente a tu mejor victoria aquí.

**Mascotas:** por defecto van dentro del dueño (así lo hace el juego [INF, P21]). «Separar mascotas» divide los hechizos del dueño por `creatureName`.

**Criterios de aceptación**
- [ ] El desglose abre en ≤ 50 ms.
- [ ] Los % son enteros redondeados por mayor resto, con «<1 %», y suman 100.

### 5.5 Amenaza
**[F1] Fila de amenaza del tanque** (activada para tanques)
- Hasta 4 hilos de color de clase: **la amenaza de cada compañero sobre tu objetivo** (`UnitDetailedThreatSituation("partyN", "target")`).
  - Contra trash: legibles, ordenados y con el más alto etiquetado.
  - Contra jefes: secretos pero dibujados, en el orden del grupo.
- **Fila del DPS** [F2]: tu amenaza sobre tu objetivo y un aviso a ≥ 90 % si es legible. Contra jefes, el estado de `UnitThreatSituation`.

**[F2] Lista del tanque** por placas de nombre:
- `NAME_PLATE_UNIT_ADDED/REMOVED` y `UNIT_THREAT_LIST_UPDATE`, con refresco limitado.
- Ordenada solo si todo es legible.
- Estado vacío: «Activa las placas de nombre enemigas».

**Patrón nil-seguro** (la API puede no devolver nada): `if issecretvalue(b) or b ~= nil then dibujar else neutro end`. Nunca `b == nil` sobre un valor posiblemente secreto.

El color «tiene el aggro» se pone en la **textura** de la barra: `barra:GetStatusBarTexture():SetVertexColorFromBoolean(b, CreateColor(...), CreateColor(...))`. Así no choca con `SetStatusBarColor`.

### 5.6 La Crónica del combate ★ ([F1] mínima, [F2] completa)
**Cuándo aparece**
| Contexto | Tarjeta | Nunca… |
|---|---|---|
| Instancia | En `ENCOUNTER_END`, victoria o derrota | en trash: tu muerte en trash pone una insignia de calavera en la pastilla |
| Mundo abierto | Élite o raro de ≥ 30 s | en peleas normales: la muerte, insignia en la pastilla (no cuentan las caídas ni el entorno) |
| JcJ | Una al final de la partida [F3] | durante la partida |

**Comportamiento**
- Se abre cuando **tú** estás fuera de combate y la sesión del combate está cerrada.
- Si empieza un combate, se pliega al instante en su pastilla, sin animación.
- A los 15 s se pliega sola. La pastilla guarda la última crónica con un contador; las anteriores van al historial.

**Contenido (victoria)**
- **Cabecera:** franja de arte de la mazmorra (§7.10), jefe, «Victoria» y duración.
- **Titular** según tu rol: `UnitGroupRolesAssigned("player")`, si no el preset, si no la mayor de tus cuotas.
  - DPS → DPS.
  - Tanque → «Aggro mantenido 96 %» (F2) o el daño recibido.
  - Sanador → sanación, sin sello de «mejora».
- **Subtítulo:**
  - «▲ 8 % sobre tu media aquí», solo si |Δ| ≥ 5 % frente a la mediana de tus últimas 5 victorias en este encuentro;
  - o «Primera victoria aquí»;
  - o «Nuevo récord».
- **Tus 3 hechizos** con mini barras.
- **Hasta 3 consejos** (§5.7), cada uno con texto corto (≤ 42 caracteres) y un chevrón que despliega el largo.
- **Del grupo, solo lo positivo:** «Más interrupciones: Krag» y «Sin muertes en el grupo».
- **Botones:** Desglose, Copiar e Informar… (F3).

**Variante derrota:** «Intento 3 · 2:41», **cuánto le quedaba al jefe** (W1), la causa de tu muerte si moriste y un consejo. Tono neutro. **No cuenta** para récords ni medias.

**Tamaño:** 320 × 260 (la franja de arte aparte).

**Criterios de aceptación**
- [ ] En una mazmorra de 30 grupos de trash y 5 jefes salen como máximo 5 tarjetas.
- [ ] Ninguna tarjeta se abre contigo en combate.
- [ ] Las derrotas no alteran récords ni medias.

### 5.7 Consejos (`Logic/Insights.lua`, reglas deterministas)
- Cada regla tiene entradas, umbral, prioridad, plantilla corta y larga, y su test.
- Si falta un dato, no dispara. **Nada inventado ni contrafactual.**
- Máximo 3 por tarjeta, por prioridad. Cada una se puede apagar.

| # | Fase | Regla | Dispara si… | Corto (≤ 42) / largo |
|---|---|---|---|---|
| C1 | F1 | Tu muerte | moriste | «Moriste por *Golpe mortal*» / «… de *Vanessa*. En los 5 s anteriores, 4.100 de daño (60 % evitable)» (solo si el resumen da tiempos legibles; se lee en la prioridad 1) |
| W1 | F1 | Progreso en derrota | derrota ∧ `remainingHealthPercent` legible [P8] | «El jefe quedó al 12 % (antes 34 %)» |
| C2 | F1 | Evitable | evitable activo aquí [P16] ∧ (tu evitable ≥ 20 % de tu vida máxima, o causó tu muerte) | «4.800 evitable de *Lluvia de fuego*» / «… (18 % de tu vida). El juego lo marca como evitable». Opción por hechizo «No avisar de este hechizo» |
| C3 | F1 | Récord | victoria ∧ ya existía una marca en la banda [L−2, L] y la misma dificultad ∧ la superas. **No hay récords de HPS para sanadores** (la HPS sube cuando el grupo recibe más daño) | «Nuevo récord: 412 DPS (antes 377)» |
| M1 | F1 | Hitos | primera victoria aquí; grupo sin muertes | «Primera victoria aquí» / «Sin muertes en el grupo» |
| C7 | F1 | Tu utilidad | ≥ 2 interrupciones o dispels tuyos | «Cortaste 3 lanzamientos: más que nadie» |
| C5 | F2 | Tiempo sin lanzar (no para sanadores) | pelea ≥ 30 s ∧ cobertura del registro ≥ 95 % ∧ ≥ 3 victorias previas aquí ∧ tu tiempo libre ≥ la mediana + 10 puntos | «Sin lanzar: 22 % (lo habitual: 9 %)» |
| T1 | F2 | Aggro del tanque | rol tanque; muestreo de `UnitThreatSituation("player","target")` a 2 Hz | «Aggro mantenido 96 % · perdido 2 veces» |
| D1 | F2 | Le quitaste el aggro | no eres tanque ∧ estado ≥ 2 en el muestreo | «Le quitaste el aggro al tanque 1 vez (1:12)» |

**Tiempo ocupado (C5):**
- intervalos START→STOP/SUCCEEDED y CHANNEL_START→STOP;
- tras un instantáneo, 1,5 s de tiempo global (1 s para pícaros y druidas felinos);
- se descuenta el tiempo muerto.

**Fuera del catálogo:**
- el reparto de hechizos (cuasi contrafactual);
- el «atacante principal» del tanque (el golpe del jefe siempre domina);
- la tendencia como consejo (ya es el subtítulo);
- el sobrecoste como consejo (es una columna).

### 5.8 Muertes [F2]
- **Vista de muertes:** quién, cuándo (FINAL) y causa (hechizo `isDeadly` o el golpe final del resumen).
- Clic → `OpenDeathRecapUI`.
- **Fingir muerte:** cazador ∧ vivo al asentarse (`UnitIsDeadOrGhost` falso), o `HasRecapEvents(id) == false` → «posible muerte fingida» [P9].

### 5.9 La Crónica de la run ★ [F2]
**Límites de la run**
- **Empieza** al entrar en una instancia de grupo.
- **Termina:**
  - al entrar en *otra* instancia, tras 15 min fuera o al dejar el grupo;
  - o con un `ENCOUNTER_START` de un encuentro ya ganado en esta run (*farming*: run nueva).
- **Nunca termina** con `UnitIsDeadOrGhost("player")` (carrera de cadáver).
- **Se muestra** en la primera calma 60 s después de la victoria sobre el último jefe conocido, o al terminar la run.

**Contenido**
- Arte de la mazmorra, duración, jefes (victorias, intentos con el % que le quedó al jefe y tiempo) y muertes con su causa.
- **Tabla del grupo:** daño, sanación, evitable, interrupciones y dispels.
- **Hazañas por umbral:**
  - «Sin bajas»;
  - «Primer intento»;
  - «Pies ligeros» (0 evitable en un jefe donde a otros sí les dio, y vivo al final);
  - «Silenciador» (≥ 5 interrupciones en la run);
  - «Récord personal».
- **Botones:**
  - «Copiar resumen» (texto ASCII para Discord);
  - «Captura limpia» (§10.6);
  - «Informar…».

### 5.10 Historial y récords [F2]
- **Historial:**
  - combates y runs con filtros;
  - un combate guardado se abre como «Resumen guardado» (de los demás, solo sus 5 hechizos principales);
  - insignias PARCIAL y PENDIENTE.
- **Récords:**
  - clave `[personaje][encounterID][dificultad][nivel]`; se consultan en la ventana [L−2, L];
  - respaldo sin `encounterID`: `sourceCreatureID` del enemigo principal; **nunca el nombre traducido**;
  - DPS (y «menos evitable por minuto vivo», solo si acabaste vivo y en encuentros con evitable);
  - cada récord guarda su desglose de hechizos (por nombre), su tiempo libre (`idle`) y la línea de las últimas 10 victorias.

### 5.11 Informar [F3] (hecho en 0.3.1: «Compartir en el chat»)
- Solo con un clic y solo con datos asentados.
- **Plantillas:** Utilidad, Daño, Sanación y Mi combate.
- **Destinos:** grupo, banda, instancia, hermandad, susurro o Copiar.
- 5 líneas por defecto, de ≤ 255 bytes, solo en ASCII. Con nombres secretos: «Jugador N (clase)».
- Nunca se envía un valor secreto: se pasa por `Secret.read` antes [P12].
- **0.3.1:** menú del medidor > «Compartir en el chat» (lo que muestra la ventana) y botón «Compartir» de la crónica (daño, o sanación si sanaste). Destinos: grupo, banda, instancia, hermandad, decir, canales unidos y Copiar; el susurro queda pendiente (los nombres de Forever llevan espacio). Cabecera siempre con «DPS Chronicle» (sin traducir); 5 jugadores por defecto (ajuste 3-10) + tu fila si estás más abajo. Nunca en combate ni con la demo. Código: `Logic/Report.lua` (puro) y `UI/Share.lua`. Cada envío anota `probes.P12_report` (canal, dentro de instancia, `InChatMessagingLockdown`, líneas enviadas).

### 5.12 Privacidad y ambiente
- **[F1] Solo yo:** tu fila, tus hechizos, tu barra fantasma y tus récords.
- **[F3] Incógnito:** en vivo, la clase; en FINAL, «Clase N» estable en la sesión.
- **[F3] Sin ranking:** sin números de posición.

### 5.13 Modo compañero [F1] ★
- Si se detecta Details!, Skada o Recount, la bienvenida ofrece: *«¿Usar junto a Details!? DPS Chronicle pondrá solo crónicas, récords y amenaza, sin ventanas de medidor.»*
- Se puede cambiar cuando quieras. Así se gana a usuarios sin pedirles que desinstalen nada.

### 5.14 Demo, capturas y autoprueba [F1]
- **`/dps demo`:** combate simulado por el mismo código de dibujado, en dos modos: «demo en vivo» (VIVO) y «demo asentado» (con el ritual).
- **`/dps shots`:** escenas públicas en inglés con nombres ficticios.
- **`/dps test`:**
  - diagnóstico (§11);
  - si `secretwrap` sirve a los addons [P3], dibuja secretos reales fuera de combate;
  - informe en disco.

### 5.15 Perfiles, medios y accesos [F3]
- **Perfiles** por cuenta o por personaje. Exportar e importar con `C_EncodingUtil.SerializeCBOR`, `CompressString` y `EncodeBase64` (BlazonGuild ✅).
- **Medios:** LibSharedMedia opcional.
- **Accesos:** fuente LDB y texto en el compartimento de addons.

---

## 6. Experiencia de usuario

### 6.1 Primer uso (30 segundos)
1. *«¿Qué haces sobre todo?»* → DPS · Sanador · Tanque. Viene preseleccionado con `UnitGroupRolesAssigned`. El interruptor «Dirijo grupos» añade la métrica Acciones.
2. Si `damageMeterEnabled = 1`: *«¿Ocultar el medidor de Blizzard? DPS Chronicle usa sus mismos datos.»* [Ocultar] [Dejarlo].
3. Si hay Details!, Skada o Recount: la oferta del modo compañero.
4. Demo de 6 s: las barras crecen en VIVO y luego el **ritual del FINAL** escribe los % y sella. Cierre: *«Listo. Tras cada jefe te contaré por qué fue así.»*

### 6.2 Flujo principal
| Momento | Qué ve el jugador |
|---|---|
| Solitario, misiones | Una pastilla con tu última cifra; no salta a cada bicho |
| Élite, mazmorra o tu muerte | La pastilla se despliega en el medidor |
| Empieza el combate | Las barras crecen; chip VIVO (un latido y quieto); la barra fantasma desde los 10 s |
| Mueres a mitad | EXACTO si tu sesión sigue abierta [P13]; si el juego la parte: «Tu parte, hasta tu muerte» |
| Se cierra la pelea | «…» y luego el **ritual del FINAL** |
| Jefe ganado o perdido | La Crónica del combate (contigo fuera de combate) |
| Último jefe y calma | La Crónica de la run [F2] |

### 6.3 Valores por defecto
| Ajuste | Por defecto |
|---|---|
| Visibilidad | En grupo o en instancia: el medidor. En solitario: **pastilla** que se despliega con élites, raros, mazmorras o tu muerte |
| Ventanas | 1 (preset del rol) |
| Sesión | Actual |
| Altura | Cabecera + 5 filas + pie exactos a escala 1.0 |
| Crónica del combate | Activada (jefes) |
| Medallas | Desactivadas |
| Sonidos | Solo récord, bajo |
| Amenaza | Fila del tanque activada para tanques |
| Nombres | Nombre de pila |
| Animaciones | Activadas («Reducir animaciones» disponible) |

### 6.4 Formato de números
- **`AbbreviateNumbers`** del juego (acepta secretos) con una configuración propia (`CreateAbbreviateConfig`). Breakpoints como (significandDivisor, fractionDivisor):

  | Desde | Divisores | Ejemplo |
  |---|---|---|
  | 1e3 | (10, 100) | 8.43K |
  | 1e4 | (100, 10) | 84.3K |
  | 1e5 | (1000, 1) | 843K |
  | 1e6 | (1e4, 100) | 1.23M |
  | 1e7 | (1e5, 10) | — |
  | 1e8 | (1e6, 1) | — |

  Por debajo de 1.000, cifras tal cual.
- **[P3b]** decide si se acepta `fractionDivisor = 100`, qué separador decimal sale en cada idioma y si el resultado es secreto. Respaldo: 2 cifras entre 1K y 10K («8.4K»).
- El mismo formateador en VIVO y FINAL (salvo el tiempo de las muertes).
- **Recuentos:** enteros. **Duraciones:** m:ss.
- **% en listas:** enteros por mayor resto, más «<1 %». Un % suelto puede llevar 1 decimal.

### 6.5 Microcopy
- **Idiomas:** inglés base y español en F1; alemán, francés y portugués (Brasil) en F4. Ajuste «Idioma».
- **Frases cortas**, con tuteo en español y los términos del cliente.
- **Etiquetas cortas por idioma**, con presupuesto de caracteres (test a 240 y a 160 px).
- **Nunca culpar:** «Recibiste daño evitable de X», no «Fallaste».
- **Limitaciones dichas claro:** *«En combate el juego oculta las cifras exactas: los porcentajes aparecen al cerrarse la pelea.»*
- **Solo ASCII y letras en los textos:** los símbolos (✔ ★ ⚠…) se dibujan como iconos (§7.8). Un test lo vigila.

### 6.6 Catálogo de estados (texto + icono)
- «Aún no hay combates. Pégale a un muñeco de entrenamiento.» [Ver demo]
- «Asentando…» · «Oculto en combate» · «Nombres ocultos por el juego» · «No guardado: la sesión ya no estaba»
- «El juego reinició sus datos» · «El juego no marca daño evitable aquí» · «Activa las placas de nombre enemigas»
- **Medidor no disponible:** el `failureReason` del juego.
- **En el historial:** «Parcial: empezó otro combate antes de terminar de leer» · «Pendiente».
- «Los ajustes se abrirán al terminar el combate».

### 6.7 Ajustes (Opciones > AddOns, `Settings` nativo)
- **Básicos:**
  - preset de rol, tema (Forja / alto contraste) y escala de texto;
  - visibilidad y crónicas sí/no;
  - consejos sí/no, nombres, «Solo yo» e idioma.
- **Por ventana** (clic derecho): métrica, sesión, visibilidad y valores.
- **Más opciones:** medallas, sonido, animaciones, amenaza, umbrales de consejos, retención, diagnóstico y (F3) perfiles, LSM e informes.

---

## 7. Diseño visual — «espectacular, pero de Forever»

### 7.1 Dirección
**La meta:** un artefacto del mundo de Warcraft, no un panel de software. Pintado, con peso: hierro oscuro, filos dorados y tinta.

**Lo que se evita:**
- brillo plástico, degradados de app móvil y «3D de render» (lección de SafeLoot);
- ornamento que robe densidad.

**El ornamento** va en las esquinas de la cabecera, en las crónicas y en el ritual. Las filas son limpias.

**Temas:**
- **F1:** **Forja**, más su variante de **alto contraste** (sin grano, sin transparencias y con contornos forzados).
- **F2:** **Obsidiana**, minimalista.

### 7.2 Momento estrella: el ritual del FINAL ★
Cuando el combate se asienta (siempre fuera de combate: sin riesgo de secretos):
1. **Trazo de tinta dorada:** cruza el medidor de izquierda a derecha en 350 ms. Es una textura de degradado con máscara en un `AnimationGroup`, sin `OnUpdate`.
2. **Escritura:** la columna % y los nombres de pila se «escriben» en la estela (fundido escalonado de 30 ms por fila).
3. **Sello:** el chip pasa de una ascua (VIVO) a un **sello de lacre** (FINAL).
4. **Crónica** (si toca): se despliega desde el borde del medidor con el mismo sello.

Con «Reducir animaciones» se queda en un fundido de 150 ms. Es la firma de DPS Chronicle: une el nombre, la honestidad del estado y el arte de Forever.

### 7.3 Tokens (fuente única: `UI/tokens.json`, que leen la maqueta y `Theme.lua`)
| Token | Forja | Alto contraste |
|---|---|---|
| fondo | `#0F1217` α 0,88 | `#000000` α 1 |
| fondo de cabecera | `#171B22` α 0,95 | `#000000` |
| borde | filete `#C8A45A` α 0,55 de 1 px + sombra negra de 1 px; esquinas de 9 px en la cabecera | `#FFFFFF` 1 px |
| relleno de barra | color de clase, degradado horizontal de α 0,38 a 0,80 | color de clase α 0,38 plano |
| filo de barra | color de clase pleno, 2 px, con resplandor de 6 px | color de clase pleno, 2 px, sin resplandor |
| pista | color de clase α 0,10 → negro α 0,25 | color de clase α 0,10 |
| hilo de cuota | blanco α 0,75, 2 px | blanco α 1 |
| texto | `#F2EBDD` con contorno negro de 1 px | `#FFFFFF` con contorno |
| texto atenuado | `#A89F8E` | `#D0D0D0` |
| oro | `#E0B65A` | `#FFD34D` |
| tu fila | filete `#FFF4D6` de 3 px + halo | filete blanco de 3 px |
| mejora / empeora | `#5FB878` ▲ / `#9AA0A6` ▼ (iconos) | igual |
| evitable / mortal | `#F08A24` / `#E5484D` (iconos) | igual |

**Tamaños** a escala 1.0: nombre 11, valor 11, cabecera 12, chip 10, titular de crónica 28 y cuerpo 12. Fórmula de tamaño mínimo: `max(tamaño, 9 / UIScale)`. La fila crece con la letra: altura ≥ letra + 5.

### 7.4 Barras y contraste (decisión tomada con cálculo y maqueta)
- **Con relleno sólido, 8 de las 9 clases no llegan a 4,5:1** con texto claro (cálculo de la revisión 2).
- **Decisión:**
  - relleno translúcido en degradado (α 0,38 en la zona del texto y 0,80 en la punta) más un **filo de 2 px a color pleno** con resplandor;
  - la identidad de clase vive en el filo y en el icono;
  - el texto, claro con contorno.
- **El filo** se ancla al borde derecho de la textura de relleno [P3: si eso hace secretos los anclajes y rompe algo, en VIVO no hay filo y en FINAL se coloca con la anchura calculada].
- `tools/contrast.py` comprueba el texto sobre el relleno en la zona del texto y sobre la pista, en cada clase y tema.

### 7.5 Tipografía (siempre por los objetos de fuente del cliente)
- **Nombres:** objetos de fuente de Blizzard, que cambian solos según el idioma del cliente.
- **Cifras:** `Fonts\ARIALN.TTF` (solo dígitos), en una columna derecha de ancho fijo.
- **Títulos:** Friz Quadrata, en dorado.
- **Titular de la crónica:** `Fonts\MORPHEUS.TTF` en idiomas latinos; en los demás, Friz.

### 7.6 Anatomía (medidas a escala 1.0)
**Fila de 18 px:** barra de 16 px + hilo de cuota de 2 px dentro, y 1 px de separación.

| Bloque | Ancho |
|---|---|
| filete propio | 3 |
| rango | 18 |
| icono de clase | 14 |
| hueco | 4 |
| nombre | flexible, anclado a los dos lados |
| valor | 52 |
| hueco | 4 |
| secundario o % | 40 |

**Reglas de ancho**
- **A 240 px**, el nombre tiene unos 99 px (unos 14 caracteres).
- **< 220 px:** desaparece el secundario.
- **< 190 px:** desaparece el número de rango (el icono queda).
- **< 170 px:** el icono de clase sustituye al nombre. El icono nunca desaparece.

**Partes fijas**
- **Pie:** 16 px.
- **Barra de desplazamiento:** oculta hasta pasar el ratón.
- **Cabecera de 22 px:** `[emblema 14][métrica ▾][sesión ▾] … [cronómetro][chip]`. Orden de recorte:
  1. el chip nunca se recorta (forma corta);
  2. desaparece el cronómetro;
  3. la métrica pasa a su etiqueta corta;
  4. la sesión se queda en icono.

**Crónica (320 × 260, más una franja de arte de 58 px):** cinta con el jefe, el resultado y la duración; titular; subtítulo; 3 hechizos con mini barras; hasta 3 consejos cortos con chevrón; la línea positiva del grupo; botones.

**Pastilla:** 120 × 22; tu cifra principal, barra fantasma e insignias (crónica nueva, muerte).

### 7.7 Color
- **Clase:** `C_ClassColor.GetClassColor(classFilename)`.
- **Enemigos:** pizarra con insignia de clasificación.
- **Modo daltónico:** CVar `colorblindMode` o la opción propia. Iconos y texto siempre; el icono de clase nunca se oculta.

### 7.8 Iconografía (sin símbolos Unicode)
Las fuentes del cliente probablemente no tienen ✔ ★ ◐ ⚠ ⏱ ⚔ [INF]: **todos los símbolos son texturas**.

**`Media/icons.tga`** (hoja propia de 16 celdas de 32 px, pintada; `tools/gen_icons.py`):
- ascua (VIVO), ojo (EXACTO), sello (FINAL), reloj de arena (asentando) y candado;
- ▲ ▼, peligro (evitable), estrella (récord) y ojo tachado;
- pluma (emblema), chevrón, interrupción y dispel.

**Texturas del cliente** [P11]:
- calavera (mortal): `Interface\TargetingFrame\UI-RaidTargetingIcon_8`;
- ✔ y ✖: `Interface\RaidFrame\ReadyCheck-Ready` y `ReadyCheck-NotReady`.

**Hechizos:** `C_Spell.GetSpellTexture`. **Clases:** atlas de clase del cliente. **Nada de especializaciones.**

Dentro de un texto se insertan con `|T…|t`.

### 7.9 Movimiento
| Animación | Duración | Detalle |
|---|---|---|
| Crecer las barras | nativa | `ExponentialEaseOut` en `SetValue` y en `SetMinMaxValues` |
| Ritual del FINAL | 350 ms + 30 ms por fila | §7.2 |
| Filas que cambian de índice | 250 ms | solo esas |
| Destello de récord | 600 ms, una vez | solo en **tu** fila |
| Entrada de la crónica | 220 ms | se despliega con el sello |
| Plegado en pastilla | 180 ms (0 si empieza un combate) | — |
| Chip VIVO | un latido al empezar | luego quieto |

«Reducir animaciones» deja la interpolación y un fundido de 150 ms. Sin `OnUpdate` permanente.

### 7.10 Arte de la mazmorra
- **Franja de la crónica (58 px)** y **cabecera de la crónica de la run (160 px)**: pantalla de carga de la instancia, sacada de las tablas del cliente (`LoadingScreens` por mapa, generadas con un script como `gen_instances.py` de SafeLoot) [P11].
- Recortada con un degradado hacia el fondo de la tarjeta.
- Respaldo: pergamino oscuro con la pluma.

### 7.11 Composición y sonido
- **Medidor:** 240 px por defecto (160–600).
- **Desglose:** 520 × 420.
- **Crónicas:** ancladas al medidor, sin salirse de la pantalla.
- **Imán** entre ventanas y bordes a 8 px.
- **ESC** cierra los paneles (`UISpecialFrames`).
- **Zonas de clic** de ≥ 16 px.
- **Sonido:** récord con `SOUNDKIT` de logro bajo; paneles con `IG_MAINMENU_OPEN/CLOSE`; nada al asentar.

### 7.12 Proceso de calidad visual (obligatorio)
1. **Maqueta HTML a escala 1:1** (`tools/mockup/`) desde `tokens.json`.
   - Fuentes aproximadas: las TTF del cliente están dentro de CASC (en `Fonts/` solo hay `.slug`).
   - Captura: `uv run --with playwright python tools/mockup/shot.py <html> <png>`, a 1x y 2x, y **mirarla**.
   - Mínimo 3 pasadas por pantalla.
2. Paso a Lua con las mismas medidas.
3. **Captura en el juego** (el autor o `/dps shots`), mirada a tamaño real a 1080p y 1440p y a escalas 1.0, 0,75 y 0,64. Lista: contraste, rejilla, cortes de texto en cada idioma, solapes y anchura mínima.
4. Ninguna pantalla se da por terminada sin la captura del juego revisada.

**Arte propio mínimo:**
- logo, `icons.tga`, grano de barra y medallas;
- proceso: vector → raster a 2× → TGA de 32 bits ajustado al píxel, mirado a 100 % y 50 %;
- estilo pintado y sin runas.

---

## 8. Accesibilidad (lista obligatoria)
- [ ] **Nunca solo color:** rango con número, estado con icono y palabra, mejora y empeora con flecha, evitable y mortal con icono, clase con icono.
- [ ] Contraste ≥ 4,5:1 del texto (`tools/contrast.py`), más el tema de alto contraste.
- [ ] Escala de texto del 80 al 150 %; la fila crece con la letra; mínimo de 9 px efectivos a cualquier escala de interfaz.
- [ ] **Voz [F4]:** `C_VoiceChat.SpeakText` lee el titular de la crónica, los récords y la causa de tu muerte.
- [ ] **Teclado y mando** (`Bindings.xml`): mostrar u ocultar, métrica, sesión, última crónica y desbloquear.
- [ ] Nada solo al pasar el ratón: todo lo del tooltip se alcanza también con un clic.
- [ ] Sin límites de tiempo: las crónicas se pliegan, no desaparecen.
- [ ] Sin destellos de más de 3 por segundo, y «Reducir animaciones».
- [ ] Tooltips en todos los controles; lenguaje llano y glosario; un clic en el chip explica el estado.

---

## 9. Arquitectura

```
DPS Chronicle/
  DPS Chronicle.toc            -- Interface 16001
  Bindings.xml
  Locales/                 -- enUS (base), esES (F1); deDE, frFR, ptBR (F4); etiquetas cortas
  Core/
    Init.lua               -- espacio de nombres, bus, módulos, idioma, /dpschronicle y /dps, envoltorio de errores
    API.lua                -- ÚNICA capa con el juego
    Secret.lua             -- Secret.read(v), hasSecrets(t) recursivo, R (restricción)
    Store.lua              -- SavedVariables: defaults, esquema, migraciones, poda (fuera de combate)
    Names.lua              -- nombre de pila (solo legibles) + caché de nombres por clase única del grupo
    State.lua              -- §4.3 por (epoch, S) y por ventana
  Logic/                   -- PURO
    Format.lua  Snapshot.lua  Fights.lua (conjuntos de sesiones)  Runs.lua  Insights.lua  Records.lua
    Compare.lua  Report.lua  SpellKeys.lua (rangos → nombre)  Casts.lua (tiempo ocupado, empaquetado)  Virtual.lua
  Modules/
    Live.lua  Capture.lua  History.lua  Deaths.lua  Threat.lua  CastLog.lua  Encounters.lua
    Diagnostics.lua  Demo.lua  Companion.lua
  UI/
    tokens.json  Theme.lua  Widgets.lua
    SecretSink.lua         -- ÚNICOS receptores de secretos
    LiveTooltip.lua        -- tooltip propio para datos en vivo
    MeterWindow.lua  Pill.lua  Ritual.lua  Breakdown.lua  FightCard.lua  RunRecap.lua  HistoryPanel.lua
    Settings.lua  Welcome.lua  Minimap.lua
  Media/                   -- icons.tga, grano, logo, medallas
  tests/                   -- run.py + specs + wow_mock.lua (secretos envenenados) + gen_runs.lua
  tools/                   -- install.py, deploy_remote.py, package.py, contrast.py, gen_icons.py, mockup/
  docs/PROMPT_MAESTRO.md
```

### 9.1 Flujo de datos
```
C_DamageMeter ─(eventos, ≤ N Hz)─► Live ─► SecretSink ─► filas · Mis hechizos · fantasma · amenaza
      │                                 ▲
      │                    State (R, cierre(S), epoch)
      └─(S cerrada)─► Capture ─(trozos con R)─► Snapshot ─► Fights ─► History · Runs · Records
                                                                   └─► Insights ─► Ritual · FightCard · RunRecap
UNIT_SPELLCAST_* (jugador) ─► CastLog ─► Casts      ENCOUNTER_* ─► Encounters ─► Fights
```

### 9.2 Bus y ciclo de vida
- **Arranque:** `ADDON_LOADED` → `Store:Init` → `OnInitialize` → `PLAYER_LOGIN` → `OnEnable`, con conciliación (§4.4.7).
- **Carga en combate** (`/reload`): el pool de filas se crea igual (los marcos no protegidos se pueden crear); solo se aplaza el registro en `Settings`.
- **Eventos internos:** `STATE_CHANGED`, `FIGHT_SETTLED`, `FIGHT_REOPENED`, `RUN_STARTED`, `RUN_ENDED` y `RECORD_BROKEN`.

### 9.3 Modelo guardado
**Fight** (claves cortas; id = `time() .. ":" .. epoch .. ":" .. S`):
- `sids{}, epoch, t, dur, lvl, map, inst, enc, diff, ok, att (intento), bossHP{}, kind (boss/trash/world/pvp)`;
- `chunks` (prioridades completas), `tailMissing`, `hpmax`, `idle`, `castCov`;
- `src[k] = {n, c, me, tot = {[tipo] = …}, d = {t, cause, win5}}`;
- `en[]`, `sp` (hechizos por `nombreNormalizado|creatureName` con la lista de spellID) y `cast` (cadena empaquetada).

**Clave de fuente:** `sourceGUID` legible, si no `nombre|clase`, si no listas por tipo.

**Retención por niveles**
| Tipo | Qué guarda | Cuántos |
|---|---|---|
| Trash | Solo totales | Últimos 300 |
| Jefe o notable | Tus hechizos, 5 de los demás y enemigos | Últimos 150 |
| Registro de lanzamientos | Cadena empaquetada (diferencias en décimas + índice de hechizo, unos 3 bytes por lanzamiento) | Últimos 20 jefes + récords |

**Run:** agregados propios. Últimas 100, independientes de los combates.

**Récord:** `[personaje][enc][diff][nivel] = {dps, evitMin, t, dur, idle, sp (top 5 por nombre), ult10, victorias}`. No se podan nunca.

**Esquema versionado** con migraciones testeadas. Un «plan B» al cargar nunca reasigna la variable guardada. La poda se hace solo fuera de combate.

**Tamaños:** base de datos serializada ≤ 1 MB y memoria total ≤ 4 MB. Comprobado con `tests/gen_runs.lua` (50 runs sintéticas con 5 y con 40 fuentes).

### 9.4 Encuentros
1. `ENCOUNTER_START/END` [P8]: es la clave de jefes, intentos, `bossHP` y récords.
2. Respaldo: `sourceCreatureID` y `classification` del enemigo principal, más una tabla de IDs de jefes generada de los datos del cliente.
3. **Nunca** se usan nombres traducidos como clave.

### 9.5 Rendimiento
- **Refresco en vivo:**
  - limitado a 4 por segundo (ajustable de 2 a 10);
  - **una lectura por par (tipo, sesión) y refresco**, compartida entre ventanas;
  - solo filas visibles y tu fila fijada, y solo si llegó un evento.
- **`R`** sale de `IsAddOnRestrictionActive` (barato), no de leer la sesión.
- **Sondeo del cierre:** cada 0,3 s, solo con algo pendiente.

### 9.6 Medición
- `/dps perf`: ms por refresco (media y p95, incluida la API), ms de captura, memoria y `collectgarbage("count")` por refresco. Las llamadas a la API crean N+1 tablas cada vez.
- **Objetivos:** ≤ 0,3 ms con 5 fuentes, ≤ 1,5 ms con 40 y ≤ 2 ms por fotograma en la captura.
- Las cifras se publican solo tras medirlas en el juego.

---

## 10. Restricciones de Forever y cómo se respetan

### 10.1 Reglas de los valores secretos [DOC + wiki `Secret_values`]
| Operación sobre un secreto (código de addon) | Resultado |
|---|---|
| Guardar y pasar a funciones | Permitido |
| `..`, `string.format`, `string.join` | Permitido (el resultado se trata como secreto) |
| Aritmética, `<`, `==`, `~=`, `#`, clave de tabla, indexar | **Error** |
| `if x` sobre un **booleano** secreto | **Error** (`isAvoidable`, `isDeadly`, `isTanking`…) |
| `issecretvalue(x)` | Booleano **no** secreto: **se puede ramificar con él** |
| `FontString:SetText/SetFormattedText`, `StatusBar:SetValue/SetMinMaxValues`, `Texture:SetTexture/SetTexCoord/SetAtlas`, `Region:SetVertexColor/SetVertexColorFromBoolean/SetAlpha/SetAlphaFromBoolean`, `AbbreviateNumbers`, `C_ClassColor.GetClassColor`, `C_Spell.GetSpellTexture` | Aceptan secretos |
| `SetWidth/SetHeight/SetSize/SetPoint`, `SetShown`, `Button:SetText`, `Curve:Evaluate`, `NumericFormatter:FormatNumber`, `…SourceFromID/FromType` (con un GUID secreto) | **No** aceptan |

- **Aspectos secretos:** un widget que recibe un secreto marca sus getters. Antes de reutilizar una región se llama a `SetToDefaults()` [P3b: ¿limpia también `HasSecretValues` de una textura? Si no, hay pools de iconos separados para vivo y asentado].
- `SetTexture(secreto)` marca todo el objeto y **contagia los anclajes**.

### 10.2 Cortafuegos (reglas de código)
1. **`UI/SecretSink.lua`** es el único receptor de valores posiblemente secretos. Lo llaman solo `Live.lua` y `Threat.lua`:
   - `SetLiveName`, `SetLiveValue`, `SetLiveBar(v, max)`, `SetLiveShare(v, total)`;
   - `SetLiveIcon`, `SetLiveBadge(bool)`, `SetLiveColorFromBoolean(b, cA, cB)` y `SetLiveGhost(v, max)`.
2. En `Live.lua` y `Threat.lua`, un campo de la API solo aparece como argumento de un método del sumidero. Se ramifica únicamente con:
   - campos *NeverSecret*;
   - `issecretvalue(...)`;
   - el índice del array.
3. **En el resto del código**, todo valor que venga de la API pasa por `Secret.read(v)` antes de compararlo, operarlo o usarlo en `if`.
4. **Patrón nil-seguro:** `if issecretvalue(v) or v ~= nil then`. Nunca `v == nil` sobre un valor posiblemente secreto.
5. **Maquetación:**
   - todo FontString de fila está anclado a los dos lados, con ancho fijo, `SetWordWrap(false)` y `SetMaxLines(1)`;
   - nada se ancla a una región que recibió un secreto (salvo el filo de la barra, con [P3]);
   - nunca `GetWidth/GetStringWidth/GetText` sobre regiones en vivo.
6. **Texto de rango:** el número va en su propio FontString, nunca concatenado con un nombre secreto.

### 10.3 Comprobaciones automáticas
- **Lint** (`tests/run.py`):
  - (a) fuera de `SecretSink`, ninguna llamada a `SetLive*` salvo desde `Live` y `Threat`;
  - (b) en `Modules/`, ningún `== nil`, `~= nil` ni `if campo` sobre campos crudos de la API sin `Secret.read` o `issecretvalue`;
  - (c) ningún símbolo fuera de ASCII y letras en `Locales/`.
- **Simulador con secretos envenenados (`newproxy`):**
  - detecta aritmética, comparación entre secretos, `#`, indexado y setters no permitidos;
  - `string.format` y `..` envueltos para aceptarlos;
  - **no detecta** `==` contra números ni `if secreto`: eso lo cubre el lint.
- **En el juego:** `/dps test` con `secretwrap` [P3] y con `addonCombatRestrictionsForced 1`.

### 10.4 Chat y mensajes
- **Informes:** tras un clic con `C_ChatInfo.SendChatMessage`, en ASCII y pasados por `Secret.read` [P12].
- **Mensajes de addon:** no hacen falta, porque cada cliente ve al grupo entero.

### 10.5 Convivencia
- Se detectan Details!, Skada y Recount, y se ofrece el modo compañero.
- Si otro addon ha reemplazado `ResetAllCombatSessions`, se anota en el diagnóstico.

### 10.6 Higiene antitaint
- Menús con `MenuUtil`. Ni cajas de edición del chat ni `ChatEdit_*`.
- **Captura limpia:** solo fuera de combate, fuera de `UIParent`; se restaura con una tecla, ESC o `PLAYER_REGEN_DISABLED`.

### 10.7 Tabla de APIs (✔ = documentación de Forever; ☐ = falta probarla en el cliente)
| API / evento | Docs | Juego |
|---|---|---|
| `C_DamageMeter` (sesiones, fuentes, eventos, duración, disponibilidad) | ✔ | ☐ P1, P2, P5 |
| `ADDON_RESTRICTION_STATE_CHANGED`, `IsAddOnRestrictionActive` | ✔ | ☐ P4, P13 |
| `issecretvalue`, `secretwrap`, aspectos, `SetToDefaults` | ✔ | ☐ P3, P3b |
| `StatusBar:SetValue/SetMinMaxValues(v, interp)` con secreto | ✔ | ☐ P3 |
| `AbbreviateNumbers` + `CreateAbbreviateConfig` | ✔ | ☐ P3b |
| `Region:SetVertexColorFromBoolean(b, ColorMixin, ColorMixin)`, `SetAlphaFromBoolean` | ✔ | ☐ P3b, P10 |
| `OpenDeathRecapUI`, `C_DeathRecap.*` | ✔ | ☐ P6 |
| `UNIT_SPELLCAST_*` (jugador) | ✔ | ☐ P7 |
| `ENCOUNTER_START/END` (`encounterUnitStatus`), `BOSS_KILL` | ✔ | ☐ P8 |
| `UnitDetailedThreatSituation`, `UnitThreatSituation` | ✔ | ☐ P10 |
| `C_ChatInfo.SendChatMessage` (restringida para macros, no para addons) | ✔ | ☐ P12 |
| `C_ChatInfo.InChatMessagingLockdown`, `GetChannelList`, `IsInGuild`, `IsInGroup(LE_PARTY_CATEGORY_INSTANCE)` | ✔ | ☐ P12 |
| `PVP_MATCH_COMPLETE` | ✔ | ☐ P20 |
| `C_EncodingUtil.*` | ✔ | ✅ (BlazonGuild) |

---

## 11. Pruebas en el juego (`/dps test`, fase 0)
Cada prueba guarda su resultado con fecha, build y lugar en `DPSChronicleDB.diagnostics` (`WTF/Account/<cuenta>/SavedVariables/DPSChronicle.lua`).

| Prueba | Pregunta |
|---|---|
| **P1** | ¿`IsDamageMeterAvailable`? ¿Hay datos con `damageMeterEnabled = 0`? |
| **P2** | Sesiones guardadas por el juego; ¿sobreviven a `/reload`? ¿Se reutilizan los ID tras un reset o un nuevo inicio de sesión? ¿Qué es `Expired`? ¿`durationSeconds` es nulo mientras la sesión sigue abierta? ¿Se para `GetSessionDurationSeconds` al cerrarse? Al encadenar grupos, ¿una sesión o varias? |
| **P3** | Con `addonCombatRestrictionsForced 1`: ¿0 errores? ¿Funciona `format("%d. %s", i, nombreSecreto)`? ¿`IsAnchoringSecret()` en la región y en una hermana anclada? ¿Se puede anclar el filo a la textura de relleno? ¿Sirve `secretwrap`? |
| **P3b** | `AbbreviateNumbers` con `fractionDivisor` 100: separador decimal por idioma, ¿resultado secreto? ¿`SetToDefaults` limpia `HasSecretValues`? Escala de `SetAlphaFromBoolean` |
| **P4** | Milisegundos entre `PLAYER_REGEN_ENABLED`, `ADDON_RESTRICTION_STATE_CHANGED` y la primera lectura legible (10 combates) |
| **P5** | Frecuencia de los eventos del medidor en combate (mediana de intervalos → Q) |
| **P6** | `OpenDeathRecapUI`; campos y tiempos de `C_DeathRecap`; ¿cuánto tiempo guarda el cliente un resumen? |
| **P7** | Eventos de lanzamiento del jugador (START/STOP/CHANNEL); ¿Disparo automático y varita lanzan SUCCEEDED? Dos rangos de un mismo hechizo (ID y nombre). ¿El ID lanzado coincide con el de `combatSpells`? |
| **P8** | ¿`ENCOUNTER_START/END` en las mazmorras de Forever? ¿`encounterUnitStatus.remainingHealthPercent` es legible? |
| **P9** | Fingir muerte en Deaths |
| **P10** | Amenaza: legible contra élites, secreta contra jefes; `SetVertexColorFromBoolean` en la textura |
| **P11** | Que carguen las TGA propias, `icons.tga`, los atlas de clase, la calavera y ReadyCheck, y las pantallas de carga por mapa |
| **P12** | Informe al grupo dentro de una instancia tras el combate |
| **P13** | Morir a mitad: ¿legible? ¿La sesión sigue o se parte? Tras resucitar y volver a entrar, ¿cuántos ID? ¿Suman la duración del encuentro? |
| **P14** | Volcado de `combatSpells` de 4 tipos en una pelea con 3 objetivos |
| **P15** | ¿Absorbs con escudos? |
| **P16** | ¿Daño evitable en mundo abierto, trash, jefe y campo de batalla? ¿Qué hechizos lo llevan? |
| **P17** | Mis hechizos en vivo con `UnitGUID("player")` |
| **P18** | ¿Dps = DamageDone? El «por segundo», ¿usa la duración de la sesión o el tiempo activo? |
| **P19** | ¿Tu propia fila es legible en combate? (si lo es, la barra fantasma puede dar números) |
| **P20** | JcJ: `PVP_MATCH_COMPLETE`, sesiones y ¿salen los enemigos como fuentes? |
| **P21** | Mascotas: ¿dentro del dueño? ¿Llevan `creatureName`? ¿Salen guardianes y tótems? |
| **P23** | `UnitAffectingCombat` en compañeros fuera de alcance |

---

## 12. Calidad y pruebas offline
- **`uv run --with lupa python tests/run.py`**, importando `lupa.lua51` explícitamente:
  1. sintaxis y TOC coherente;
  2. specs de `Logic/`;
  3. escenarios del addon completo contra `tests/wow_mock.lua`:
     - combate con secretos y cierre por sesión;
     - captura interrumpida (PARCIAL) y reanudación con comprobación de identidad;
     - FINAL revocado por un evento tardío;
     - muerte a mitad (EXACTO);
     - `DAMAGE_METER_RESET` y subida de `epoch`;
     - `/reload` en combate y conciliación;
     - jefe partido en 2 sesiones y cosido;
     - derrota y victoria; carrera de cadáver; farming;
  4. sin globales filtradas ni errores registrados;
  5. claves iguales en todos los idiomas, etiquetas cortas dentro de su presupuesto y textos solo con ASCII y letras;
  6. lint (§10.3);
  7. tamaño de la base de datos con `gen_runs.lua`.
- **Rutas dobles:** el `xpcall` de Lua 5.1 y el del juego.
- **Mutaciones:** romper a propósito la máquina de estados, el cortafuegos y las reglas de consejos, y comprobar que los tests lo detectan.
- **Contraste:** `tools/contrast.py` sobre `tokens.json`.
- **Definición de terminado:**
  - tests en verde y CHANGELOG actualizado;
  - criterios de aceptación marcados;
  - captura del juego revisada (si es visual);
  - prueba en el juego hecha o señalada como pendiente.

---

## 13. Fases
| Fase | Contenido | Sale cuando… |
|---|---|---|
| **0 — Diagnóstico** | `/dps test` (P1–P23), demo, instalación en los dos PCs | P1–P8 y P13–P19 leídos y anotados en §10.7 (el autor hace las pruebas) |
| **1 — Primera beta pública** | Máquina de estados, captura, Medidor (≤ 2 ventanas), tabla por métrica, Mis hechizos en vivo, desglose (Hechizos y Atacantes), sesiones del juego + «Solo jefes», barra fantasma, pastilla de solitario, fila de amenaza del tanque, **ritual del FINAL**, **Crónica mínima** (C1, W1, C2, C3, M1, C7), récords básicos, «Solo yo», modo compañero, tema Forja + alto contraste, ajustes básicos, bienvenida, inglés y español | 1 hora de juego real sin errores y capturas revisadas → **beta en CurseForge con el sí del autor** |
| **2 — Las Crónicas completas** | Crónica de la run, C5, T1 y D1, muertes, historial, Comparar, Enemigos, lista de amenaza, fila del DPS, Esta run y Trash desde el último jefe, Obsidiana | 3 runs reales con crónicas correctas |
| **3 — Social y ajustes** | Informes, Incógnito, Sin ranking, perfiles, LSM, LDB, JcJ («Esta partida»), hasta 4 ventanas | Probado en grupo y en un campo de batalla |
| **4 — Pulido** | Voz, alemán, francés y portugués, `/dps shots`, accesibilidad al 100 % | Lista de accesibilidad completa |

---

## 14. Instalación y distribución
- **Este PC:** `python tools/install.py` copia a `C:/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns/DPSChronicle` y verifica cada archivo con SHA256. Falla si el TOC lista algo que no viaja.
- **Sobremesa:** `python tools/deploy_remote.py --yes`.
  - Toma el destino de `tools/remote.local.json`, ignorado por git.
  - Se niega si WoW está abierto allí; con `--live`, solo archivos cambiados.
  - Sin `--yes` solo enseña lo que haría.
- **Paquete:** `python tools/package.py` genera `dist/DPS Chronicle-<versión>.zip`, verificado byte a byte. `.pkgmeta` excluye `tests/`, `docs/`, `tools/` y `research/`.
- **CurseForge:**
  - Forever 1.60.1, como **Beta** (el tipo hay que ponerlo cada vez); licencia MIT;
  - página honesta y capturas en inglés con nombres tapados;
  - comentarios activados.
- **GitHub:** `FomoDonkey/DPS Chronicle`, sin datos personales.
- **Cada publicación (GitHub o CurseForge) necesita el sí explícito del autor.**

---

## 15. Riesgos
| Riesgo | Mitigación |
|---|---|
| Blizzard cambia qué es secreto | Lectura solo en `API.lua` y `SecretSink`; P3 en cada build |
| La semántica de sesiones no es la supuesta | Cierre por sesión con 3 señales, combates como conjuntos de sesiones, FINAL revocable, P2 y P13 primero |
| Encadenar grupos impide leer | Trozo de prioridad 1 en `Activating`, cola persistente con identidad |
| IDs reutilizados | `epoch` + comprobación de identidad |
| `ENCOUNTER_*` no dispara | Respaldo por `creatureID` (§9.4) |
| Absorbs o evitable vacíos | Se ocultan; las reglas que dependen de ellos no disparan |
| Rangos de hechizo | Clave por nombre normalizado |
| Glifos inexistentes | Hoja de iconos propia; lint de ASCII |
| Consejos que suenan a sermón | Umbrales, máximo 3, contra ti mismo, apagables |
| Rendimiento con 40 | Lectura compartida, solo filas visibles, `/dps perf` |
| Rechazo a los addons hechos con IA | Calidad visible, página honesta, autor visible |

---

## 16. Glosario
| Término | Significado |
|---|---|
| **VIVO / EXACTO / FINAL** | Oculto por el juego (en combate) / legible con la pelea abierta / legible, cerrado y guardado |
| **Asentar** | Cerrar, leer y sellar (el ritual) |
| **Parcial** | Combate que no se pudo leer entero porque empezó otro |
| **Barra fantasma** | Tu ritmo en vivo frente a tu récord, sin leer cifras secretas |
| **Daño evitable / mortal** | Lo que el juego marca como evitable / como golpe que mata |
| **Run** | Una pasada por una mazmorra |
| **Sesión virtual** | Suma o diferencia de datos guardados (solo jefes, esta run…) |

---

## 17. Registro de iteraciones del prompt
- **v1:** primera versión desde `research/` y el método de SafeLoot y BlazonGuild.
- **v2**, tras la crítica 1 (60 hallazgos, 3 críticos) y la mía:
  - máquina de estados `readable × closed`;
  - captura por `sessionID`;
  - `combatSpellDetails` corregido;
  - Mis hechizos en vivo e inactividad;
  - cuota del total en vivo;
  - amenaza dibujable contra jefes;
  - sesiones virtuales y modo compañero;
  - reglas de crónica por contexto;
  - catálogo de consejos;
  - tabla por métrica y anatomía;
  - tokens con valores;
  - `SecretSink` y lint;
  - modelo por clave estable con retención por niveles;
  - pruebas P13–P21.
- **v3**, tras la crítica 2 (≈ 45 hallazgos, 5 críticos), mis 3 pasadas de maqueta y mis comprobaciones en la documentación:
  - **Cierre por sesión:**
    - sin depender del combate del grupo (fallaba en JcJ, bandas y grupos del mundo);
    - `ENCOUNTER_END` pasa a ser una pista;
    - FINAL revocable;
    - combate = conjunto de `(epoch, S)`;
    - chips por tipo de sesión, en lista ordenada;
    - PARCIAL fuera del chip;
    - `R` desde `IsAddOnRestrictionActive`;
    - lectura final en `Activating`;
    - cola persistente con comprobación de identidad;
    - conciliación tras `/reload`;
    - nunca un GUID secreto como argumento.
  - **Consejos:**
    - C5 rehecho con tiempo ocupado, sin sanadores, contra tu mediana y con cobertura;
    - fuera C6 y C8;
    - C3 sin «récord» en la primera victoria ni récords de HPS para sanadores;
    - C4 pasa a subtítulo;
    - nuevos W1 (vida restante del jefe en la derrota), T1 y D1 (aggro) y M1 (hitos).
  - **Visual:**
    - el **ritual del FINAL** como momento estrella;
    - **barra fantasma de ritmo** (segura con secretos);
    - relleno translúcido + filo de clase (decidido con cálculo y maqueta);
    - iconos propios en vez de Unicode;
    - breakpoints reales de `AbbreviateNumbers`;
    - anatomía con reglas por ancho;
    - chip corto;
    - crónica de 320 × 260 con consejos cortos y largos;
    - pastilla para jugar en solitario.
  - **Datos:**
    - rangos → clave por nombre;
    - mascotas por `creatureName`;
    - registro de lanzamientos empaquetado;
    - campos nuevos;
    - récords por dificultad y nivel.
  - **Amenaza:** la fila del tanque enseña a los compañeros sobre tu objetivo.
  - **Fases:** crónica mínima y ritual en la primera beta pública; Enemigos, Obsidiana, ventanas extra y casi todas las sesiones virtuales, más tarde.
- **v4 (final de la fase de diseño)**, tras una revisión **dirigida** de §4.3 y §4.4 (13 defectos, 2 críticos; 9 escenarios simulados paso a paso):
  - el cierre depende solo de un ID nuevo o del silencio con `R`; duración congelada, `Expired` y `ENCOUNTER_END` solo acortan Q;
  - recaptura silenciosa sin agotar revocaciones;
  - `seen` por época, sin suponer que los ID crecen;
  - `S` puede estar vacío (primer inicio, `CURRENT_SESSION_UPDATED`);
  - cola de varios trabajos;
  - un trozo = una llamada;
  - lectura en `Activating` con presupuesto real;
  - `R` no basta: se comprueba cada lectura;
  - conciliación en dos momentos;
  - reglas de identidad y de época;
  - FINAL como propiedad del combate, no de la sesión;
  - salida de «…» a los 10 s;
  - ventanas por ID con copia guardada;
  - Q inicial de 4 s.
  - **Criterio de parada:** las tres revisiones independientes coinciden en que otra ronda sobre el papel ya solo aportaría retoques. Lo que queda abierto (semántica de sesiones, cadencia de eventos, secretos en widgets, rangos, mascotas, glifos) solo se resuelve con las pruebas P1–P23 en el juego. **Se cierra el diseño y empieza el desarrollo.**

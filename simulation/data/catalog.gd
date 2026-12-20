extends RefCounted
## Catálogos estáticos: tipos de edificio, ministerios, modelos económicos,
## obras públicas, promesas y pesos de necesidades. Sin estado.
## Las constantes son de sólo lectura: copiarlas con duplicate(true) antes de
## guardarlas en el estado de la partida.

const SAVE_VERSION := 1

# Tipos de lote. res/jobs = capacidad bruta por piso (cada distrito la escala).
const BUILDINGS := {
	"vacant":     {"label": "Terreno vacío", "res": 0.0, "jobs": 0.0, "sector": "", "floors": [0, 0], "lots": [1, 1], "rent": "", "cost": 0.0, "months": 0, "pollution": 0.0},
	"house":      {"label": "Casas", "res": 0.8, "jobs": 0.0, "sector": "", "floors": [1, 2], "lots": [1, 1], "rent": "residential", "cost": 850.0, "months": 6, "pollution": 0.0},
	"apartments": {"label": "Departamentos", "res": 1.0, "jobs": 0.0, "sector": "", "floors": [4, 30], "lots": [1, 3], "rent": "residential", "cost": 1150.0, "months": 14, "pollution": 0.0},
	"offices":    {"label": "Oficinas", "res": 0.0, "jobs": 1.0, "sector": "services", "floors": [3, 40], "lots": [1, 4], "rent": "office", "cost": 1350.0, "months": 18, "pollution": 0.0},
	"retail":     {"label": "Comercios", "res": 0.0, "jobs": 1.0, "sector": "commerce", "floors": [1, 3], "lots": [1, 2], "rent": "retail", "cost": 950.0, "months": 6, "pollution": 0.05},
	"mixed":      {"label": "Uso mixto", "res": 0.6, "jobs": 0.4, "sector": "commerce", "floors": [3, 18], "lots": [1, 2], "rent": "mixed", "cost": 1200.0, "months": 14, "pollution": 0.02},
	"hotel":      {"label": "Hotel", "res": 0.0, "jobs": 0.5, "sector": "tourism", "floors": [4, 25], "lots": [1, 2], "rent": "hotel", "cost": 1400.0, "months": 16, "pollution": 0.02},
	"factory":    {"label": "Fábrica", "res": 0.0, "jobs": 0.8, "sector": "industry", "floors": [1, 3], "lots": [1, 4], "rent": "industrial", "cost": 700.0, "months": 10, "pollution": 1.0},
	"warehouse":  {"label": "Depósito", "res": 0.0, "jobs": 0.3, "sector": "logistics", "floors": [1, 2], "lots": [1, 4], "rent": "logistics", "cost": 450.0, "months": 6, "pollution": 0.3},
	"informal":   {"label": "Asentamiento informal", "res": 1.6, "jobs": 0.1, "sector": "commerce", "floors": [1, 3], "lots": [1, 1], "rent": "", "cost": 0.0, "months": 0, "pollution": 0.2},
}
const DEVELOPABLE := ["house", "apartments", "offices", "retail", "mixed", "hotel", "factory", "warehouse"]
const SECTORS := ["commerce", "services", "industry", "logistics", "tourism"]
const JOBS_PER_FIRM := {"commerce": 8.0, "services": 25.0, "industry": 60.0, "logistics": 30.0, "tourism": 40.0}
# Producto mensual por trabajador (USD) antes de productividad y precios.
const OUTPUT_PER_WORKER := {"commerce": 2300.0, "services": 4300.0, "industry": 3900.0, "logistics": 2900.0, "tourism": 2100.0}
const EXPORT_SHARE := {"commerce": 0.05, "services": 0.25, "industry": 0.55, "logistics": 0.3, "tourism": 0.9}
const SECTOR_DEMAND_KEY := {"commerce": "retail_demand", "services": "office_demand", "industry": "industrial_demand", "logistics": "industrial_demand", "tourism": "hotel_demand"}

# Plantillas de mezcla de usos del suelo por tipo de barrio.
const MIX_TEMPLATES := {
	"centro": {"apartments": 0.30, "offices": 0.28, "retail": 0.14, "mixed": 0.12, "hotel": 0.07, "house": 0.02, "warehouse": 0.02, "factory": 0.0, "vacant": 0.05},
	"residencial_alto": {"apartments": 0.52, "house": 0.12, "offices": 0.08, "retail": 0.10, "mixed": 0.10, "hotel": 0.03, "warehouse": 0.0, "factory": 0.0, "vacant": 0.05},
	"residencial_medio": {"apartments": 0.42, "house": 0.25, "offices": 0.04, "retail": 0.12, "mixed": 0.08, "hotel": 0.01, "warehouse": 0.02, "factory": 0.01, "vacant": 0.05},
	"popular": {"house": 0.50, "apartments": 0.18, "retail": 0.10, "mixed": 0.03, "warehouse": 0.05, "factory": 0.05, "informal": 0.03, "offices": 0.0, "hotel": 0.0, "vacant": 0.06},
	"industrial": {"house": 0.28, "apartments": 0.12, "factory": 0.20, "warehouse": 0.16, "retail": 0.10, "mixed": 0.04, "offices": 0.02, "hotel": 0.0, "vacant": 0.08},
	"periferia": {"house": 0.58, "apartments": 0.08, "retail": 0.10, "warehouse": 0.06, "factory": 0.04, "mixed": 0.02, "informal": 0.02, "offices": 0.0, "hotel": 0.0, "vacant": 0.10},
}

const MINISTRIES := {
	"education": "Educación", "health": "Salud", "security": "Seguridad", "justice": "Justicia",
	"transport": "Transporte", "infrastructure": "Infraestructura", "housing": "Vivienda",
	"industry": "Industria", "commerce": "Comercio", "tourism": "Turismo", "culture": "Cultura",
	"environment": "Medioambiente", "energy": "Energía", "water": "Agua y saneamiento",
	"waste": "Recolección de residuos", "social": "Desarrollo social",
}
const MINISTRY_ORDER := ["education", "health", "security", "justice", "transport", "infrastructure", "housing", "industry", "commerce", "tourism", "culture", "environment", "energy", "water", "waste", "social"]
# Servicios que cobran tarifas al usuario cuando se privatizan.
const TARIFF_MINISTRIES := ["transport", "energy", "water", "waste", "health", "education"]
# Penalización de cobertura por clase cuando un servicio está privatizado.
const PRIVATE_COVERAGE_PENALTY := {"baja": 0.45, "media": 0.15, "alta": 0.0}

const CLASSES := ["baja", "media", "alta"]
const AGES := ["joven", "adulto", "mayor"]
const PARTICIPATION := {"joven": 0.38, "adulto": 0.78, "mayor": 0.08}
const VOTING_SHARE := {"joven": 0.62, "adulto": 1.0, "mayor": 1.0}
const RENTER_SHARE := {"baja": 0.45, "media": 0.33, "alta": 0.22}
const FLOOR_AREA := {"baja": 18.0, "media": 28.0, "alta": 45.0}
const CAR_OWNERSHIP := {"baja": 0.18, "media": 0.45, "alta": 0.8}

# Pesos de necesidades para la felicidad (se normalizan al usarlos).
const NEED_WEIGHTS := {
	"baja":  {"econ": 0.22, "job": 0.18, "housing": 0.14, "safety": 0.10, "health": 0.10, "edu": 0.06, "transport": 0.06, "env": 0.04, "culture": 0.02, "freedom": 0.04, "services": 0.04},
	"media": {"econ": 0.18, "job": 0.12, "housing": 0.12, "safety": 0.13, "health": 0.10, "edu": 0.09, "transport": 0.08, "env": 0.05, "culture": 0.04, "freedom": 0.05, "services": 0.04},
	"alta":  {"econ": 0.14, "job": 0.06, "housing": 0.06, "safety": 0.18, "health": 0.10, "edu": 0.10, "transport": 0.07, "env": 0.08, "culture": 0.06, "freedom": 0.08, "services": 0.07},
}
const AGE_NEED_ADJUST := {
	"joven": {"job": 0.04, "culture": 0.03, "health": -0.04, "safety": -0.02},
	"adulto": {},
	"mayor": {"health": 0.08, "job": -0.06, "safety": 0.02, "culture": -0.02, "edu": -0.02},
}
# Preferencias de localización por clase (migración interna).
const LOCATION_WEIGHTS := {
	"baja":  {"afford": 1.0, "safety": 0.4, "access": 0.6, "amenity": 0.2, "env": 0.1, "jobs": 0.5},
	"media": {"afford": 0.6, "safety": 0.6, "access": 0.5, "amenity": 0.4, "env": 0.2, "jobs": 0.3},
	"alta":  {"afford": 0.2, "safety": 0.9, "access": 0.3, "amenity": 0.7, "env": 0.4, "jobs": 0.1},
}

# Modelos económicos: preajustes de políticas. Ninguno es "correcto": cada uno
# cambia incentivos y la simulación determina las consecuencias.
const ECONOMIC_MODELS := {
	"privatizacion_total": {"label": "Privatización total", "econ": 0.95, "private_share": 0.9, "tax_mult": 0.6, "rent_control": 0, "business_regulation": 0.15, "env_regulation": 0.25, "state_builder": false, "planned": 0.0, "investors": true},
	"liberal": {"label": "Economía liberal", "econ": 0.5, "private_share": 0.6, "tax_mult": 0.85, "rent_control": 0, "business_regulation": 0.35, "env_regulation": 0.4, "state_builder": false, "planned": 0.0, "investors": true},
	"mixta": {"label": "Economía mixta", "econ": 0.0, "private_share": 0.3, "tax_mult": 1.0, "rent_control": 0, "business_regulation": 0.5, "env_regulation": 0.5, "state_builder": false, "planned": 0.0, "investors": true},
	"socialdemocrata": {"label": "Socialdemocracia", "econ": -0.35, "private_share": 0.15, "tax_mult": 1.2, "rent_control": 1, "business_regulation": 0.6, "env_regulation": 0.6, "state_builder": true, "planned": 0.0, "investors": true},
	"socialismo": {"label": "Socialismo municipal", "econ": -0.7, "private_share": 0.05, "tax_mult": 1.4, "rent_control": 2, "business_regulation": 0.75, "env_regulation": 0.65, "state_builder": true, "planned": 0.4, "investors": true},
	"comunismo": {"label": "Comunismo", "econ": -1.0, "private_share": 0.0, "tax_mult": 1.0, "rent_control": 2, "business_regulation": 0.9, "env_regulation": 0.5, "state_builder": true, "planned": 1.0, "investors": false},
}

# Obras públicas por distrito. cost en M (se multiplica por cost_scale de la ciudad).
const PUBLIC_WORKS := {
	"pavimento": {"label": "Pavimento", "cost": 6.0, "months": 2, "mods": {"infra": 0.10, "road": 0.08}, "maintenance": 0.0},
	"parque": {"label": "Parque", "cost": 4.0, "months": 3, "mods": {"green": 0.08}, "maintenance": 0.05},
	"escuela": {"label": "Escuela", "cost": 8.0, "months": 6, "mods": {"edu": 0.05}, "maintenance": 0.12},
	"hospital": {"label": "Hospital", "cost": 25.0, "months": 12, "mods": {"health": 0.07}, "maintenance": 0.35},
	"comisaria": {"label": "Comisaría", "cost": 6.0, "months": 4, "mods": {"police": 0.08}, "maintenance": 0.15},
	"prevencion": {"label": "Prevención del delito", "cost": 3.0, "months": 1, "mods": {"police": 0.05, "social": 0.03}, "maintenance": 0.05},
	"iluminacion": {"label": "Iluminación", "cost": 2.0, "months": 1, "mods": {"police": 0.03}, "maintenance": 0.02},
	"defensa_inundaciones": {"label": "Defensa contra inundaciones", "cost": 30.0, "months": 14, "mods": {"flood": -0.5}, "maintenance": 0.05},
	"centro_cultural": {"label": "Centro cultural", "cost": 7.0, "months": 6, "mods": {"culture": 0.06}, "maintenance": 0.08},
	"reparaciones": {"label": "Reparaciones", "cost": 5.0, "months": 1, "mods": {"infra": 0.06}, "maintenance": 0.0, "repair": 12.0},
	"vivienda_social": {"label": "Vivienda social", "cost": 18.0, "months": 12, "mods": {}, "maintenance": 0.04, "housing": true},
	"parque_industrial": {"label": "Parque industrial", "cost": 12.0, "months": 8, "mods": {"industry_zone": 0.03}, "maintenance": 0.05},
	"urbanizacion": {"label": "Urbanización de asentamientos", "cost": 10.0, "months": 8, "mods": {"infra": 0.05, "social": 0.03}, "maintenance": 0.05, "formalize": true},
}

# Promesas de campaña. classes: grupos que valoran la promesa.
const PROMISES := {
	"reducir_delito": {"label": "Reducir el delito 10 puntos", "classes": ["baja", "media", "alta"], "boost": 3.0},
	"bajar_desempleo": {"label": "Bajar el desempleo 2 puntos", "classes": ["baja", "media"], "boost": 4.0},
	"no_subir_impuestos": {"label": "No subir impuestos", "classes": ["media", "alta"], "boost": 3.5},
	"mejorar_educacion": {"label": "Mejorar la educación 4 puntos", "classes": ["baja", "media"], "boost": 2.5},
	"construir_viviendas": {"label": "Construir 3 complejos de vivienda social", "classes": ["baja"], "boost": 5.0},
	"nueva_linea": {"label": "Inaugurar una nueva línea de subte o tren", "classes": ["media", "baja"], "boost": 3.0},
	"bajar_tarifas": {"label": "No aumentar la tarifa del transporte", "classes": ["baja", "media"], "boost": 3.0},
	"presupuesto_equilibrado": {"label": "Cerrar el año sin déficit", "classes": ["alta", "media"], "boost": 2.5},
	"ciudad_verde": {"label": "Reducir 10% la contaminación", "classes": ["media", "alta"], "boost": 2.0},
	"atraer_inversion": {"label": "Aumentar 30% la inversión privada", "classes": ["alta", "media"], "boost": 3.0},
}

# Acciones que requieren una ley del Concejo en democracia.
const LAW_ACTIONS := ["set_tax", "set_privatization", "set_economic_model", "set_rent_control", "set_zoning",
	"set_toll", "set_vacant_land_tax", "set_business_regulation", "set_env_regulation", "expropriate",
	"term_limit_reform", "postpone_elections", "approve_debt", "build_rail", "set_price_controls"]
const SUPERMAJORITY_ACTIONS := ["term_limit_reform", "postpone_elections", "expropriate"]

const POLICE_APPROACHES := {"comunitaria": {"social": -0.25, "speed": 0.7, "abuse": 0.02}, "equilibrada": {"social": 0.0, "speed": 1.0, "abuse": 0.05}, "mano_dura": {"social": 0.45, "speed": 1.4, "abuse": 0.15}}

static func ideology_label(econ: float, social: float) -> String:
	if social > 0.55:
		if econ < -0.3:
			return "Autoritarismo de izquierda"
		if econ > 0.3:
			return "Autoritarismo de derecha"
		return "Populismo autoritario"
	if econ <= -0.75:
		return "Comunismo"
	if econ <= -0.45:
		return "Socialismo"
	if econ <= -0.15:
		return "Socialdemocracia"
	if econ < 0.15:
		return "Centrismo" if social > -0.3 else "Progresismo de centro"
	if econ < 0.5:
		return "Liberalismo" if social < 0.25 else "Conservadurismo"
	return "Libertarismo" if social < 0.2 else "Derecha conservadora"

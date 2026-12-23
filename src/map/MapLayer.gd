extends Node2D

# ---------------------------------------------------------------------------
# MapLayer: uno dei due layer di disegno di CityMap (città espansa v0.8.0).
#
# CityMap separa il rendering STATICO (terreno, fiume, strade, ponti, blocchi
# urbani, lotti ed edifici dei quartieri — cambia solo al rebuild del layout)
# dal rendering DINAMICO (overlay concessioni, distributori, cittadini, etichette,
# avvisi, hover, riflessi dell'acqua — cambia a ogni frame/evento). I due layer
# sono nodi figli distinti: ridisegnandone uno non si ridisegna l'altro, quindi
# la geometria non viene riprocessata a ogni frame (vedi CityMap).
#
# Il _draw di un layer DELEGA a un metodo della mappa owner (owner_map), passing
# il layer stesso come CanvasItem: le draw_* colpiscono così il layer (non il
# owner). method è il nome del metodo da invocare (es. "_draw_static_content").
# ---------------------------------------------------------------------------

var owner_map: Node
var method: StringName = &""


func _draw() -> void:
	if owner_map != null and owner_map.has_method(method):
		owner_map.call(method, self)

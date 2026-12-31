shader_type spatial;
render_mode cull_disabled, world_vertex_coords, depth_prepass_alpha;
// Ближняя листва с мягким краем. На ходу ветка перед небом летит, а небо стоит, и TAA такие точки не сглаживает:
// резкий край мелькал. Сплошная середина пишет глубину, край смешивается.
#define SOFT
#include "res://trees/leaf.gdshaderinc"

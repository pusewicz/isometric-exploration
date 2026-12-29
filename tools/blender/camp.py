import os
import sys

sys.path[:0] = [os.path.dirname(os.path.realpath(__file__)), os.path.join(os.path.dirname(os.path.realpath(__file__)), "camp")]

import people
import pixel
import tiles
import world

pixel.reset(7)
world.make(tiles.LAYER)
people.bake(tiles.LAYER)
pixel.export("camp")
world.write_level(pixel.ROOT)
pixel.tiles("camp", tiles.make())

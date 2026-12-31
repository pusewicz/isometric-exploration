import os
import sys

sys.path[:0] = [os.path.dirname(os.path.realpath(__file__)), os.path.join(os.path.dirname(os.path.realpath(__file__)), "camp")]

import extras
import north
import people
import pixel
import tiles
import world

pixel.reset(7)
world.make(tiles.LAYER)
extras.make()
people.bake(tiles.LAYER)
north.make()
pixel.export("camp")
world.write_level(pixel.ROOT)
pixel.tiles("camp", tiles.make())

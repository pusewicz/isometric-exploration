import os
import sys

sys.path[:0] = [os.path.dirname(os.path.realpath(__file__)), os.path.join(os.path.dirname(os.path.realpath(__file__)), "camp")]

import cemetery
import east
import extras
import ghost
import north
import parts
import people
import pixel
import south
import strangers
import tiles
import wardrobe
import world

pixel.reset(7)
parts.make_materials()
world.make()
extras.make()
people.bake()
north.make()
cemetery.make()
ghost.make()
east.make()
strangers.make()
south.make()
wardrobe.make()
pixel.export("camp")
world.write_level(pixel.ROOT)
pixel.tiles("camp", tiles.make())

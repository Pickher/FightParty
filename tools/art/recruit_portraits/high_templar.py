"""Recruitment livery for the High Templar's untextured, +X facing scan."""
import numpy as np


VIEWS = {"high_templar": (1., -.56, .48)}


def paint(_unit, triangles, island):
    # Original glTF coordinates, with height in Y and the palm facing +X.
    x, y, z = triangles[:, :, :3].mean(axis=1).T
    r = abs(z)
    finish = np.full(len(y), "gold", dtype="<U12")
    body = island == 3

    # The two ribbon ends, cape and three embroidered hanging cloth panels
    # are separate pieces. Follow the cloth edges through the scanned folds.
    finish[island < 2] = "champagne"
    finish[(island < 2) & (x < -.28)] = "blue"
    finish[island == 4] = "navy"
    finish[np.isin(island, [5, 6])] = "cyan"
    cape = island == 2
    finish[cape] = "cobalt"
    edge = abs(z - .057 + y*.063)
    finish[cape & ((edge > .17) | (y < .124))] = "gold"
    finish[cape & (edge > .184)] = "champagne"
    # A woven chevron shifts with the sweep of the cloak.
    seam = y - edge*.65
    finish[cape & (seam < .196) & (edge <= .17) & (y >= .124)] = "navy"
    finish[cape & (abs(seam-.196) < .015)] = "gold"
    panel = np.isin(island, [7, 8, 9])
    finish[panel] = "navy"
    finish[panel & ((y < .355) | (r > .164) | (island == 9))] = "gold"
    finish[panel & ((y < .319) | ((island == 9) & (r < .021)))] = "ivory"

    # Foot guards and shin plates close around a dark flexible knee.
    leg = body & (y < .496)
    finish[leg] = "navy"
    finish[leg & (y < .277)] = "gold"
    finish[leg & (y < .092)] = "navy"
    finish[leg & (x > .217) & (y < .087)] = "gold"
    finish[leg & (y > .164) & (y < .264) & (x > .108)] = "ivory"
    finish[leg & (y > .125) & (y < .176) & (x > .195)] = "navy"
    finish[leg & (y > .275) & (y < .387) & (x < .09)] = "champagne"
    finish[leg & (y > .395) & (x > .075)] = "gunmetal"

    # Gauntlets, the abdominal plate and its tapered central gem.
    arm = body & (r > .126) & (y > .438) & (y < .738)
    finish[arm] = "gunmetal"
    finish[arm & (y > .568) & (y < .708)] = "gold"
    finish[arm & (y > .60) & (y < .679) & (r > .213)] = "ivory"
    finish[arm & (y > .617) & (y < .656) & (r > .254)] = "cyan"
    finish[arm & (y > .53) & (y < .574)] = "champagne"
    finish[arm & (y < .535)] = "cobalt"
    finish[arm & (y < .505)] = "cyan"
    chest = body & (r <= .126) & (y > .496) & (y < .791)
    finish[chest & (y < .697)] = "navy"
    finish[chest & (y < .646) & (x > .14)] = "gold"
    finish[chest & (y > .723)] = "ivory"
    gem = chest & (x > .161) & (abs(z-.015)/.033 + abs(y-.735)/.048 < 1.)
    finish[gem] = "blue"
    finish[gem & (x > .18)] = "cyan"

    # A raised ivory inlay follows the upward sweep of the pauldrons.
    crest = body & (y > .724) & (r > .074)
    finish[crest] = "gold"
    arc = y - .95*np.maximum(.0, r-.132)
    finish[crest & (arc > .759) & (arc < .811) & (x > .082)] = "ivory"
    finish[crest & ((y > .916) | (r > .245))] = "champagne"
    finish[crest & (r > .224) & (r < .259) & (y > .858) & (y < .899)] = "cobalt"
    finish[crest & (r > .11) & (r < .173) & (y > .84) & (x < .009)] = "bronze"

    # Gold hood, shadowed face, a diamond cut into the forehead and eye slits.
    hood = body & (y > .79) & (r <= .074)
    finish[hood] = "gold"
    finish[hood & (x > .158) & (y < .921)] = "navy"
    finish[hood & (y < .827) & (x > .171)] = "gold"
    finish[hood & (x > .172) & (abs(y-.857-.34*r) < .008)] = "cyan"
    finish[hood & (x > .19) & (y > .871)] = "ivory"
    finish[hood & (x > .194) & (abs(z+.007)/.032 + abs(y-.904)/.03 < 1.)] = "blue"
    finish[hood & (x > .207)] = "cyan"
    return finish

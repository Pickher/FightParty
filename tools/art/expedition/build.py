"""Rebuild the six expedition rigs. Usage: python3 tools/art/expedition/build.py [tank ...]"""
import argparse
from importlib import import_module
from rig import NAMES

GENERATORS = dict(demolisher='infantry', medic='infantry', tank='armor', pyro='armor',
                  transport='air', star='air')

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('units', nargs='*', metavar='unit', help=', '.join(NAMES))
    for key in parser.parse_args().units or NAMES:
        if key not in GENERATORS:
            parser.error('unknown unit: '+key)
        import_module(GENERATORS[key]).build(key)

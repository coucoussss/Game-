"""Construit une carte. Usage : python map.py <dossier d'assets> <sortie> <depot|town|quarry|bunker> [échantillons]"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
exec(compile(open(f"{HERE}/kit.py").read(), "kit.py", "exec"), globals())
exec(compile(open(f"{HERE}/maps/{MAP}.py").read(), f"maps/{MAP}.py", "exec"), globals())
finish()

"""Synthetic BF1NAVP2 header and padding. No menu or game assets."""
import struct


def navigation_pack(entries):
    directory = entries * 96
    return struct.pack("<8sIIIIQ", b"BF1NAVP2", 2, 3779779, entries, directory, 32 + directory + 1) + bytes(directory + 1)

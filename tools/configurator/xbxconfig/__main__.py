import sys


def _from_terminal():
    """Run from a terminal, not opened with a double-click."""
    if sys.platform == "win32":
        import ctypes  # noqa: PLC0415

        # A console .exe always has a console; a double-click's holds only this
        # program (one-file build: PyInstaller's launcher and Python). 0 on error.
        ids = (ctypes.c_uint32 * 8)()
        n = ctypes.windll.kernel32.GetConsoleProcessList(ids, len(ids))
        return n > (2 if getattr(sys, "frozen", False) else 1)
    return sys.stdin is not None and sys.stdin.isatty()


def main():
    args = sys.argv[1:]
    if args == ["--gui"] or (not args and not _from_terminal()):
        from .gui import main as gui  # noqa: PLC0415

        gui()
    else:
        from .cli import main as cli  # noqa: PLC0415

        cli(args or ["--help"])


if __name__ == "__main__":
    main()

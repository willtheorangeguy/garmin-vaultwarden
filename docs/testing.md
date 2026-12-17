# Testing

```sh
python -m unittest discover -s tests -p "test_*.py"
```

Build the test PRG and launch the simulator. With the SDK bin directory on PATH, run:

```powershell
python scripts/ciq.py test
python scripts/ciq.py simulator
monkeydo build/Vaultwarden-tests.prg fr170 /t
```

The tests use synthetic encrypted records from `mock/sync.json`.

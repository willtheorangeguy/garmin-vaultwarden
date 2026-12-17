# Development

Install the [Connect IQ SDK](https://developer.garmin.com/connect-iq/sdk/), fr170 profile, Java and Python 3.10 or later. Generate a DER developer key with the Monkey C VS Code extension and place it in the ignored `.local/developer-key.der` file. Pass `--key` to select another key and set `CONNECTIQ_SDK` to override SDK discovery.

```sh
python scripts/ciq.py doctor
python scripts/ciq.py sideload
python scripts/ciq.py package
python scripts/ciq.py test
```

Run [tests](testing.md) using synthetic data.

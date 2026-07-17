# fx-service — tiny CAP provider (OData + HCQL + eventing)

A minimal SAP CAP app serving foreign-exchange rates over **OData and HCQL**. It is the
"second, native CAP system" in the [walkthrough](../GUIDE.md): consumed by the Sales
Cockpit via CAP's API packaging (`cds export` → `npm add`), replicated with
`@federation.replicate` in delta mode, and the source of the `RateChanged` event that
triggers event-driven micro-runs.

> Requires **`@sap/cds` 10** for the HCQL endpoint. On CDS 9 it still runs over OData.

## Layout

```
fx-service/
├── apis/fx-service/                  exported API package (cds export srv/fx-service.cds --data)
├── db/
│   ├── schema.cds                    fx.ExchangeRates
│   └── data/fx-ExchangeRates.csv     seed rates (USD→EUR, GBP→EUR, ...)
└── srv/
    ├── fx-service.cds                @hcql @odata service, updateRate / updateRateAndNotify, RateChanged event
    └── fx-service.js                 action handlers + event emit
```

Endpoints once running: OData `http://localhost:4005/odata/v4/fx`, HCQL `http://localhost:4005/hcql/fx`.

## Run

```bash
npm install
npm run watch          # cds watch --port 4005
```

## Actions

```http
# silent update — picked up by the consumer's next scheduled delta run
POST http://localhost:4005/odata/v4/fx/updateRate
Content-Type: application/json

{ "currency": "USD", "rate": 0.9250 }

# update + RateChanged event — triggers an immediate micro-run in the consumer
POST http://localhost:4005/odata/v4/fx/updateRateAndNotify
Content-Type: application/json

{ "currency": "USD", "rate": 0.9312 }
```

## Re-export the API package

After changing `srv/fx-service.cds`:

```bash
npm run export         # cds export srv/fx-service.cds --data → apis/fx-service/
```

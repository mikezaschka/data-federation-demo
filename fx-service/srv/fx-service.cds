using { fx } from '../db/schema';

// Served over BOTH OData and HCQL. When a CAP consumer connects (CAP-to-CAP on CDS 10),
// the remote client auto-selects HCQL because of the @hcql annotation.
// Explicit @path makes the endpoints deterministic for the talk:
//   OData → /odata/v4/fx    HCQL → /hcql/fx
@hcql
@odata
service FXService @(path: 'fx') {
    entity ExchangeRates as projection on fx.ExchangeRates;

    // Update a single rate (bumps `modifiedAt`) — no notification. Changes are
    // picked up by the consumer's next scheduled DELTA run.
    action updateRate(currency : String(3), rate : Decimal(10, 4)) returns ExchangeRates;

    // Update a single rate AND notify subscribers via the declared event below —
    // consumers can react immediately instead of waiting for the schedule.
    action updateRateAndNotify(currency : String(3), rate : Decimal(10, 4)) returns ExchangeRates;

    // Declared CDS event. When emitted, CAP publishes it to the configured
    // messaging channel automatically (file-based messaging in this demo).
    event RateChanged {
        currency : String(3);
        rate     : Decimal(10, 4);
    }
}

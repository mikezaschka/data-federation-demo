namespace fx;

// Foreign-exchange reference rates, quoted against a common base currency (EUR).
// `rate` converts 1 unit of `currency` into `base`.
entity ExchangeRates {
    key currency   : String(3);   // ISO 4217, e.g. 'USD'
        base       : String(3);   // quote/base currency, e.g. 'EUR'
        rate       : Decimal(10, 4);
        modifiedAt : Timestamp;    // delta field for incremental replication
}

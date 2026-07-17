using { northwind_v4 as northwind } from './external/northwind-v4';
using { FXService as fx } from 'data-federation-demo-fx-api'; 

service SalesCockpit {

     // Local entity
    entity CustomerNotes {
        key ID        : UUID;
            customer  : Association to SalesCockpit.Customers; // → Northwind V4 (remote)
            author    : String(100);
            note      : String(500);
            createdAt : Timestamp;
    }
   
    @federation.delegate
    entity Customers           as
        projection on northwind.Customers {
            CustomerID  as customerId,
            CompanyName as companyName,
            ContactName as contactName,
            City        as city,
            Country     as country,
            notes : Association to SalesCockpit.CustomerNotes
                        on notes.customer = $self
        };

    @federation.delegate
    entity GermanCustomers           as
        projection on northwind.Customers {
            CustomerID  as ID,
            CompanyName as companyName,
            ContactName as contactName,
            City        as city,
            Country     as country,
        } where Country = 'Germany';

    // Response cache (cds-caching): identical queries are answered from the
    // cache within the TTL; every query variation goes to the remote.
    @federation.delegate: { cache: { strategy: 'response', ttl: 60000 } }
    entity Suppliers as projection on northwind.Suppliers {
        SupplierID  as supplierId,
        CompanyName as companyName,
        City        as city,
        Country     as country
    };

    // Entity cache (pipeline snapshot): the full entity lands in SQLite once;
    // ANY filter/sort/aggregation is served locally within the TTL.
    @federation.delegate: { cache: { strategy: 'entity', ttl: 5000 } }
    entity Products as projection on northwind.Products;

    @federation.replicate: { preload: true, schedule: 30000 }
    entity SalesOrders         as
        projection on northwind.Orders {
            OrderID     as orderId,
            OrderDate   as orderDate,
            Freight     as freight,
            ShipCountry as shipCountry,
            CustomerID  as customerId,
            notes : Association to many SalesCockpit.CustomerNotes
                        on notes.customer.customerId = $self.customerId,
            shipment : Association to one SalesCockpit.Shipments
                        on shipment.orderId = $self.orderId
        };

    // Shipment tracking — replicated from a plain REST API (no CDS model, so no
    // projection: the entity is declared locally, `source` + `rest` describe the wire).
    @federation.replicate: {
        source  : 'TrackingAPI',
        schedule: 30000,
        preload : true,
        mode    : 'delta',
        delta   : { field: 'updatedAt' },
        rest    : {
            path      : '/api/shipments',
            pagination: { type: 'offset', pageSize: 50 },
            deltaParam: 'modifiedSince',
            dataPath  : 'results'
        }
    }
    entity Shipments {
        key orderId   : Integer;
            status    : String(20);
            carrier   : String(40);
            updatedAt : Timestamp;
    }


    // FX rates — replicated from the CAP app. CAP-to-CAP → HCQL is auto-selected.
    @federation.replicate: {
        schedule: 60000,
        preload : true,
        mode    : 'delta',
        delta   : { field: 'modifiedAt' }
    }
    entity ExchangeRates       as
        projection on fx.ExchangeRates {
            currency,
            base,
            rate,
            modifiedAt
        };

    // Join two replicated remotes locally: total freight per country, converted to EUR.
    entity FreightByCountryEUR as
        select from SalesOrders as o
        cross join ExchangeRates as fx {
            o.shipCountry            as country,
            sum(o.freight * fx.rate) as freightEUR
        }
        where
                fx.currency = 'USD'
            and fx.base     = 'EUR'
        group by
            o.shipCountry;       
}
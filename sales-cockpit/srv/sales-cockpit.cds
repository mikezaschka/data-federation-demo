using {northwind_v4 as northwind} from './external/northwind-v4';
using {FXService as fx} from 'data-federation-demo-fx-api';

@odata @mcp: 'agent'
service SalesCockpit {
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
            // backlink: local notes for a remote customer
            notes : Association to many SalesCockpit.CustomerNotes
                        on notes.customer = $self
        };

    @federation.delegate
    entity GermanCustomers     as
        projection on northwind.Customers {
            CustomerID  as ID,
            CompanyName as companyName,
            ContactName as contactName,
            City        as city,
            Country     as country,
        }
        where
            Country = 'Germany';

    @federation.delegate: {cache: {
        strategy: 'response',
        ttl     : 60000
    }}
    entity Suppliers           as
        projection on northwind.Suppliers {
            SupplierID  as supplierId,
            CompanyName as companyName,
            City        as city,
            Country     as country
        };

    // Entity cache (pipeline snapshot): ANY query served locally within the TTL
    @federation.delegate: {cache: {
        strategy: 'entity',
        ttl     : 5000
    }}
    entity Products            as projection on northwind.Products;

    @federation.replicate: {
        preload : true,
        schedule: 30000
    }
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

    @federation.replicate: {
        schedule: 60000,
        preload : true,
        mode    : 'delta',
        delta   : {field: 'modifiedAt'}
    }
    entity ExchangeRates       as
        projection on fx.ExchangeRates {
            currency,
            base,
            rate,
            modifiedAt
        };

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

    @federation.replicate: {
        source  : 'TrackingAPI',
        schedule: 30000,
        preload : true,
        mode    : 'delta',
        delta   : {field: 'updatedAt'},
        rest    : {
            path      : '/api/shipments',
            pagination: {
                type    : 'offset',
                pageSize: 50
            },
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
}

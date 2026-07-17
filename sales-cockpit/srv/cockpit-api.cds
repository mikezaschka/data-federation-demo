using { SalesCockpit } from './sales-cockpit';

// A plain REST API on top of the federated service — for consumers that
// don't speak OData (mobile apps, scripts, other systems).
@protocol: 'rest'
service CockpitAPI @(path: '/api') {

    type CustomerInfo {
        customerId  : String;
        companyName : String;
        city        : String;
        country     : String;
    }

    type NoteInfo {
        author : String;
        note   : String;
    }

    type OrderStats {
        orderCount   : Integer;
        totalFreight : Decimal(15, 2);
    }

    type CustomerBrief {
        customer   : CustomerInfo;
        notes      : many NoteInfo;
        orderStats : OrderStats;
    }

    function customerBrief(customerId : String) returns CustomerBrief;
}

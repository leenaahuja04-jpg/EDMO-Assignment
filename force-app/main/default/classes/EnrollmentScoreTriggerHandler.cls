public with sharing class EnrollmentScoreTriggerHandler {

    public static void afterInsert(List<Enrollment_Score__c> newScores) {
        
        Map<Id, Enrollment_Score__c> latestByContact = new Map<Id, Enrollment_Score__c>();
        Map<Id, Enrollment_Score__c> historicalLatest = new Map<Id, Enrollment_Score__c>();
        Map<Id, String> contactIdToPriority = new Map<Id, String>();
        List<Contact> contactsToUpdate = new List<Contact>();

        for (Enrollment_Score__c es : newScores) {

            if (es.Contact__c == null){ 
                continue; 
            }

            Enrollment_Score__c existing = latestByContact.get(es.Contact__c);
            if (existing == null || isMoreRecent(es, existing)) {
                latestByContact.put(es.Contact__c, es);
            }
        }

        if(latestByContact.isEmpty()){ 
            return; 
        }

        for (Enrollment_Score__c es : [SELECT Id, Contact__c, Score__c, Scored_At__c
                                       FROM Enrollment_Score__c
                                       WHERE Contact__c IN :latestByContact.keySet() AND Id NOT IN :newScores
                                       ORDER BY Scored_At__c DESC]){
            
            if (!historicalLatest.containsKey(es.Contact__c)) {
                historicalLatest.put(es.Contact__c, es);
            }
        }
        
        for (Id contactId : latestByContact.keySet()) {

            Enrollment_Score__c batchRec = latestByContact.get(contactId);
            Enrollment_Score__c historicalRec = historicalLatest.get(contactId);
            Enrollment_Score__c winner = batchRec;
            if (historicalRec != null && isMoreRecent(historicalRec, batchRec)) {
                winner = historicalRec;
            }

            contactIdToPriority.put(contactId, scoreToPriority(winner.Score__c));
        }

        for (Id contactId : contactIdToPriority.keySet()) {

            contactsToUpdate.add(new Contact(Id = contactId, Enrollment_Priority__c = contactIdToPriority.get(contactId)));
        }

        if(!contactsToUpdate.isEmpty()){
            update contactsToUpdate;
        }
    }

    private static Boolean isMoreRecent(Enrollment_Score__c a, Enrollment_Score__c b) {
        if (a.Scored_At__c == null) { return false; }
        if (b.Scored_At__c == null) { return true;  }
        return a.Scored_At__c > b.Scored_At__c;
    }

    @TestVisible
    private static String scoreToPriority(Decimal score) {
        if(score == null) { return 'Cold'; }
        if(score >= 75) { return 'Hot';  }
        if(score >= 40) { return 'Warm'; }
        return 'Cold';
    }
}
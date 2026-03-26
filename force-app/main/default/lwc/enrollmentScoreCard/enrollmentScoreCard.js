import { LightningElement, api, wire, track } from 'lwc';
import { getRelatedListRecords } from 'lightning/uiRelatedListApi';

const PRIORITY_CLASS_MAP = {
    Hot: 'priority-badge priority-badge--hot',
    Warm: 'priority-badge priority-badge--warm',
    Cold: 'priority-badge priority-badge--cold',
};

export default class EnrollmentScoreCard extends LightningElement {

    @api recordId;
    @track scoreData = null;
    @track errorMessage = null;
    @track isLoading = true;

    get hasError() {
        return !!this.errorMessage;
    }

    get hasNoScore() {
        return !this.isLoading && !this.hasError && this.scoreData === null;
    }

    get priorityBadgeClass() {
        const priority = this.scoreData?.priority;
        return PRIORITY_CLASS_MAP[priority] || PRIORITY_CLASS_MAP.Cold;
    }

    @wire(getRelatedListRecords, {
        parentRecordId: '$recordId',
        relatedListId: 'Enrollment_Scores__r',
        fields: ['Enrollment_Score__c.Score__c', 'Enrollment_Score__c.Recommended_Action__c',
                    'Enrollment_Score__c.Source_System__c', 'Enrollment_Score__c.Scored_At__c'],
        sortBy: ['-Enrollment_Score__c.Scored_At__c'],
        pageSize: 1
    })
    wiredScores({ error, data }) {

        this.isLoading = false;
        if(data) {
            const records = data.records;
            if (records.length > 0) {

                const record = records[0].fields;
                const score = record.Score__c?.value;
                const recommendedAction = record.Recommended_Action__c?.value;
                const sourceSystem = record.Source_System__c?.value;
                const scoredAt = record.Scored_At__c?.value;

                this.scoreData = {
                    score,
                    recommendedAction,
                    sourceSystem,
                    scoredAt,
                    priority: this.derivePriority(score)
                };
            } else {
                this.scoreData = null;
            }
            this.errorMessage = null;
        } 
        else if (error) {
            this.scoreData = null;
            this.errorMessage = error.body?.message || 'An unexpected error occurred while retrieving the enrollment score.';
        }
    }

    derivePriority(score) {
        if (score === null || score === undefined) {
            return 'Cold';
        }
        if (score >= 75) {
            return 'Hot';
        }
        if (score >= 40) {
            return 'Warm';
        }
        return 'Cold';
    }
}
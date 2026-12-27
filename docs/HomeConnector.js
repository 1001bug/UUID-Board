export class HomeConnector {
    constructor() {
        this.app = document.querySelector("body");

        this.csrfToken  = document.documentElement.dataset.csrfToken;

/*
IDEA:

EventStream - waiting for LOG, fetch one chat HTML fragment -> replace notify (.row)
Fetch Poll - interval fetch for WHOLE chat list -> replace notify (.menu3)

to handle: rename chat, export chat (Dialog tag), get word-list

all other thing in HomeUI

 */

        this.mode = 0; //0 - eventSource, 1 - fetchFallback

        this.eventSource = null
        this.eventSourcesRetry = 5
        this.eventSourcesRetryDelay = 1_000;
        this.eventSourcesPingId = null;
        this.eventSourcesPingInterval = 30_000; //15s from server, 30s wait limit
        this.eventSourcesUrl = document.documentElement.dataset.urlEvents;

        this.urlHome = document.documentElement.dataset.urlHome;
        //this.wordListUrl = document.documentElement.dataset.urlWordList;

        this.fetchFallbackInterval = 25_000;
        this.fetchFallbackIntervalStep = 1_000;



        //bind(this) if cleaner
        document.addEventListener('visibilitychange', this.onVisibilitychange.bind(this));

        //this.app.addEventListener('fetch_once', this.fetchOnce.bind(this));

        //POLL
        this.scheduleCheckId;
        this.scheduleCheckInterval = 30_000;
        this.scheduleCheckIntervalStep = 1_000;
    }

    setupConnection() {
        this.notifyConnectionStatus('Setup', 'default');

        if(this.eventSourcesRetry > 0 ) {
            console.log('SetUp SEE');
            this.setupEventSource()
        } else {
            console.log('SetUp fallback');
            this.setupFallbackSource();
        }
    }
    setupFallbackSource() {
        this.notifyConnectionStatus('Poll', 'fetch');
        this.fetchPolling(this.scheduleCheckInterval);
    }
    fetchPolling(delay) {
        const now = new Date();
        if(this.scheduleCheckId) clearTimeout(this.scheduleCheckId);
        console.log('Fetching Polling...', delay, now);

        this.fetchAllOnce()
            .then( () => {
                let newDelay =  delay + this.scheduleCheckIntervalStep;
                console.log(`set next fetchPolling after ${newDelay} msec`)
                this.scheduleCheckId = setTimeout(() => {
                    this.fetchPolling(newDelay)
                }, newDelay)
                this.notifyConnectionStatus('Poll', 'fetch');
            })
    }
    setupEventSource() {

        this.notifyConnectionStatus('Connecting', 'sse');

        if(this.evtSource) this.evtSource.close();

        this.evtSource = new EventSource(this.eventSourcesUrl, {withCredentials: true,});


        this.evtSource.onopen = () => {
            console.log('SSE onopen');
            this.notifyConnectionStatus('Online', 'sse');
            this.fetchAllOnce()
        };
        this.evtSource.onerror = (err) => {
            console.error("SSE onerror", err);
            this.evtSource.close();
            this.eventSourcesRetry -= 1;

            this.notifyConnectionStatus(`Reconnecting ${this.eventSourcesRetry + 1}`, 'sse');

            setTimeout(()=>{
                this.setupConnection()
            },this.eventSourcesRetryDelay)

            this.eventSourcesRetryDelay += this.eventSourcesRetryDelay;
        }

        this.evtSource.onmessage = (event) => {
            console.log("SSE onmessage:", event.data);
        }
        // new_message

        this.evtSource.addEventListener('log', (event) => {
            console.log("EventSource LOG:", event.data);
            const data = JSON.parse(event.data);
            switch(data.type) {
                case 'new_message':
                case 'new_clear':
                    const threadId = data['thread_id'];
                    this.fetchOneChat(threadId)
                    break;
                case 'new_reaction':
                case 'new_join':
                    console.log("SSE not useful message type", data.type);
                    break;
                default:
                    console.error("SSE unknown message type", data.type);
            }
        })




        ;
        this.evtSource.addEventListener("ping", (event) => {
            console.log("EventSource PING:", event.data);
            this.eventSourcesRetry = 5; //magic number !!!!

            this.notifyConnectionStatus('Ping', 'sse');

            if(this.eventSourcesPingId) clearTimeout(this.eventSourcesPingId);
            this.eventSourcesPingId = setTimeout(()=>{
                console.log("EventSource PING DELAYED. ReSetup Connection");
                this.setupConnection()
            }, this.eventSourcesPingInterval)
        })

    }



    notifyReplaceAllChatsHtml (htmlFragment) {
        const event = new CustomEvent("replaceAllChats", {
            detail: {htmlFragment},
            bubbles: false,
            cancelable: true
        });
        this.app.dispatchEvent(event);
    }
    notifyReplaceOneChatHtml (htmlFragment) {
        const event = new CustomEvent("replaceOneChat", {
            detail: {htmlFragment},
            bubbles: false,
            cancelable: true
        });
        this.app.dispatchEvent(event);
    }
    notifyConnectionStatus (status, type) {
        const event = new CustomEvent("connectionStatus", {
            detail: {time: new Date().getTime(), status, type },
            bubbles: false,
            cancelable: true
        });
        this.app.dispatchEvent(event);
    }

    fetchAllOnce() {
        console.log('Fetch ChatOnce');
        //refresh
        const urlWithRefresh = new URL(this.urlHome, window.location.origin);
        urlWithRefresh.searchParams.set('refresh', 1);
        return fetch(urlWithRefresh.toString(), {
            method: 'GET',
            credentials: 'include',
            headers: {
                'X-Requested-With': 'XMLHttpRequest'
            },
        })
            .then(response => {
                if (!response.ok) throw new Error(`${response.status}`);

                if (response.status === 204) { console.info('response 204');return; }
                if (response.status === 200) return response.text().then(this.notifyReplaceAllChatsHtml.bind(this));
            })
            .catch((error) => {
                console.error('fetchAllOnce:', error)
                this.notifyConnectionStatus('fetchAllOnce', 'catch')
            });
    }


    fetchOneChat(threadId) {

        const urlWithId = new URL(this.urlHome, window.location.origin);
        urlWithId.searchParams.set('t_id', threadId);


        console.log('Fetch fetchOneChat',urlWithId.toString());
        return fetch(urlWithId.toString(), {
            method: 'GET',
            credentials: 'include',
            headers: {
                'X-Requested-With': 'XMLHttpRequest'
            },
        })
            .then(response => {
                if (!response.ok) throw new Error(`${response.status}`);
                return response.text().then(this.notifyReplaceOneChatHtml.bind(this));
            })
            .catch((error) => {
                console.error('fetchOneChat:', error)
                this.notifyConnectionStatus('fetchOneChat', 'catch')
            });
    }


    onVisibilitychange(event) {
        if (document.visibilityState === 'visible') {
            console.log('onVisibilitychange: Page is now in the foreground');
            this.setupConnection()
            //scheduleCheck(msgArea);
        } else {
            console.log('onVisibilitychange: Page moved to the background');
            //if (visChangeTimeoutId) clearTimeout(visChangeTimeoutId);
            //if (scheduleCheckId) clearTimeout(scheduleCheckId);
        }
    }



    //public method to call from HomeUi
    fetchWords(url) {
        //if (wordList) return;

        let wordList = new Array();

        //const url = document.documentElement.dataset.urlWordList;
        return fetch(url, {
            method: 'POST',
            credentials: 'include',
            headers: {
                'Content-Type': 'application/x-www-form-urlencoded',
                'Accept': 'application/json',
                'X-CSRF-Token': this.csrfToken
            },
            body: "wordlist=wordlist"
        })
            .then(res => {
                if (!res.ok)
                    throw new Error(`ERROR: ${res.status}`);
                return res.json()
            })


    }



    fetchExportChat(urlExport){
        return fetch(urlExport, {
            method: 'GET',
            credentials: 'include',
            headers: {
                'X-Requested-With': 'XMLHttpRequest',
            }
        })
            .then(res => {
                if (!res.ok)
                    throw new Error(`ERROR: ${res.status}`);
                return res.text()
            })
            .catch((error) => {
                console.error('fetchOneChat:', error)
                this.notifyConnectionStatus('ExportChat', 'catch')
            });
            //.then(text => showExport(text))
    }






}


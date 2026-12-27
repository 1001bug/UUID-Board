//TODO: keep connection TYPE in variable, send connection TYPE with every Event (fetchResult, lastPing etc)

export class ChatConnector {
    constructor() {
        this.app = document.querySelector("body.app");

        this.threadId = document.documentElement.dataset.threadId;
        this.lastIndex = document.documentElement.dataset.lastIndex;
        this.csrfToken  = document.documentElement.dataset.csrfToken;



        this.mode = 0; //0 - eventSource, 1 - fetchFallback

        this.eventSource = null
        this.eventSourcesRetry = 5
        this.eventSourcesRetryDelay = 1_000;
        this.eventSourcesPingId = null;
        this.eventSourcesPingInterval = 30_000; //15s from server, 30s wait limit
        this.eventSourcesUrl = document.documentElement.dataset.urlEvents;

        this.fetchUrl = document.documentElement.dataset.urlCheck;
        this.fetchFallbackInterval = 25_000;
        this.fetchFallbackIntervalStep = 1_000;

        //this.fetchReactUrl = document.documentElement.dataset.urlPatch;


        //bind(this) if cleaner
        document.addEventListener('visibilitychange', this.onVisibilitychange.bind(this));

        this.app.addEventListener('post_new_message', this.postMessage.bind(this));
        this.app.addEventListener('fetch_chat_once', this.fetchChatOnce.bind(this));
        this.app.addEventListener('new_reaction', this.reactMessage.bind(this));
        //this.app.addEventListener('post_new_message', (e) => this.postMessage(e));


        //POLL
        this.scheduleCheckId;
        this.scheduleCheckInterval = 30_000;
        this.scheduleCheckIntervalStep = 1_000;



        this.inFlightPromise = false;
        this.dirty = false;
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


        this.fetchChatOnce('poll_fetch')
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
            this.fetchChatOnce('sse_onopen').then( r => console.log('fetchChatOnce, sse_onopen, R',r))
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



        // new_join
        // new_change
        // new_message
        this.evtSource.addEventListener('log', (event) => {
            console.log("EventSource LOG:", event.data);
            const data = JSON.parse(event.data);
            switch(data.type) {
                case 'new_message':
                    if(data.thread_id === this.threadId) {
                        //setTimeout(()=>{
                        //this.fetchChatOnce('sse_new_message').then( () => this.notifyConnectionStatus('new_message', 'sse'))
                        //},0);
                        this.fetchChatOnce('sse_new_message').then( (r) => console.info('EventSource "new_message": done fetchChatOnceNEW; r=',r))
                    }
                    else
                        this.notifyNewMessageOther()
                        //document.querySelector('svg.home-icon').classList.add('has-new')

                    break;
                case 'new_reaction':
                    this.fetchOneMessage(data.index).then( () => this.notifyConnectionStatus('new_reaction', 'sse'))
                    break;
                case 'new_join':
                    if(data.thread_id === this.threadId) {
                        this.notifyConnectionStatus('new_join', 'sse')
                    } else {
                        console.warn('New join in Other threadId');
                    }
                    break;
                case 'new_clear':
                    if(data.thread_id === this.threadId) {
                        this.notifyConnectionStatus('new_clear', 'sse')
                    } else {
                        console.warn('New clear in Other threadId');
                    }
                    break;
                default:
                    console.error("SSE unknown message type", data.type);
            }

        })
        this.evtSource.addEventListener('html', (event) => {
            //console.log("EventSource html len ", event.data.length);
            const logEvent = new CustomEvent("newLog", {
                detail: {htmlFragment:event.data},
                bubbles: false,
                cancelable: true
            });
            this.app.dispatchEvent(logEvent);
        })



        ;
        this.evtSource.addEventListener("ping", (event) => {
            //console.log("EventSource PING:", event.data);

            if(event.data.length > 10) {
                const t = JSON.parse(event.data);
                if('ping' in t && t.ping > 15){
                    this.eventSourcesPingInterval = t.ping * 2000; //2 time in millisecond
                }
            }
            //reset see Retry limit
            this.eventSourcesRetry = 5; //magic number !!!!



            this.notifyConnectionStatus('Ping', 'sse');

            if(this.eventSourcesPingId) clearTimeout(this.eventSourcesPingId);
            this.eventSourcesPingId = setTimeout(()=>{
                console.log("EventSource PING DELAYED. ReSetup Connection");
                this.setupConnection()
            }, this.eventSourcesPingInterval)
        })

    }


    notifyNewMessageReaction (data) {
        console.log('notifyNewMessageReaction', data);
        const event = new CustomEvent("updateReaction", {
            detail: {...data},
            bubbles: false,
            cancelable: true
        });
        this.app.dispatchEvent(event);
    }
    notifyNewMessageHtml (htmlFragment) {
        const event = new CustomEvent("newMessage", {
            detail: {htmlFragment},
            bubbles: false,
            cancelable: true
        });
        this.app.dispatchEvent(event);
    }
    notifyReplaceMessageHtml (htmlFragment) {
        const event = new CustomEvent("replaceMessage", {
            detail: {htmlFragment},
            bubbles: false,
            cancelable: true
        });
        this.app.dispatchEvent(event);
    }
    notifyNewMessageOther () {
        const event = new CustomEvent("newMessageOther", {
            detail: {other: true},
            bubbles: false,
            cancelable: true
        });
        this.app.dispatchEvent(event);
    }

    notifyNewMessageLastCheck (type) {
        const event = new CustomEvent("newMessageLastCheck", {
            detail: {time: new Date().getTime(), type},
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
/*
    fetchChatOnce(trigger = 'default') {
        console.log('Fetch ChatOnce, this.lastIndex=',this.lastIndex);
        const urlWithId = new URL(this.fetchUrl, window.location.origin);
        urlWithId.searchParams.set('after', this.lastIndex);
        urlWithId.searchParams.set('trigger', trigger);


        return fetch(urlWithId, {
            method: 'GET',
            credentials: 'include',
            headers: {
                'X-Requested-With': 'XMLHttpRequest'
            },
        })
            .then(response => {
                if (!response.ok) throw new Error(`${response.status}`);
                const lastIndexNew = Number(response.headers.get('X-Last-Index-New') ?? '-1');
                this.lastIndex = lastIndexNew > this.lastIndex ? lastIndexNew : this.lastIndex;
                console.log('X-Last-Index-New',lastIndexNew,'lastIndex',this.lastIndex);
                //if (h === 'true') this.notifyNewMessageOther();
                //TODO: notify for manual FETC, return lastFetchTime and current CONNECTION_TYPE
                if (response.status === 204) { console.info('fetchChatOnce: response 204');return; }
                if (response.status === 200) return response.text().then(this.notifyNewMessageHtml.bind(this));
            })
            //.then( () => this.notifyNewMessageLastCheck())
            .catch((error) => {
                console.error('fetchChatOnce:', error)
                this.notifyConnectionStatus('fetchChatOnce', 'catch')
            });
    }
*/
    fetchChatOnce(trigger = 'default') {
        if (this.inFlightPromise) {
            this.dirty = true;
            return this.inFlightPromise;
        }

        this.inFlightPromise = this._fetchChatOnce(trigger);
        return this.inFlightPromise;
    }
    async _fetchChatOnce(trigger = 'default') {
        let r = false;
        try {
            do {
                this.dirty = false;

                console.log('fetchChatOnceNEW, this.lastIndex=',this.lastIndex);
                const urlWithId = new URL(this.fetchUrl, window.location.origin);
                urlWithId.searchParams.set('after', this.lastIndex);
                urlWithId.searchParams.set('trigger', trigger);

                this.notifyConnectionStatus('fetching', 'sse');
                const response = await fetch(urlWithId, {
                method: 'GET',
                credentials: 'include',
                headers: {'X-Requested-With': 'XMLHttpRequest'},});

                if(!response.ok) {
                    console.error('fetchChatOnceNEW:', response.status)
                    this.notifyConnectionStatus('fetchChatOnceNEW', 'catch')
                } else if (response.status === 204) {
                    console.info('fetchChatOnceNEW: response 204');
                    r = true;
                } else if (response.status === 200) {
                    const lastIndexNew = Number(response.headers.get('X-Last-Index-New') ?? '-1');
                    this.lastIndex = lastIndexNew > this.lastIndex ? lastIndexNew : this.lastIndex;
                    console.log('fetchChatOnceNEW: X-Last-Index-New',lastIndexNew,'lastIndex',this.lastIndex);

                    const html = await response.text();
                    this.notifyNewMessageHtml.call(this,html);
                    r = true;
                }
            } while (this.dirty);

            this.notifyConnectionStatus('fetching_done', 'sse');
            return r;
        } finally { this.inFlightPromise = null; }
    }


    fetchOneMessage(index) {
        //TODO: use URL() api
        const urlWithId = new URL(this.fetchUrl, window.location.origin);
        urlWithId.searchParams.set('index', index);
        //urlWithId.toString()

        console.log('Fetch fetchOneMessage');
        return fetch(urlWithId.toString(), {
            method: 'GET',
            credentials: 'include',
            headers: {
                'X-Requested-With': 'XMLHttpRequest'
            },
        })
            .then(response => {
                if (!response.ok) throw new Error(`${response.status}`);
                return response.text().then(this.notifyReplaceMessageHtml.bind(this));
            })
            .catch((error) => {
                console.error('fetchOneMessage:', error)
                this.notifyConnectionStatus('fetchOneMessage', 'catch')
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

    postMessageResult(responseOk, responseStatus) {
        const rEvent = new CustomEvent("post_new_message_result", {
            detail: {responseOk, responseStatus},
            bubbles: false,
            cancelable: true
        });
        this.app.dispatchEvent(rEvent);

    }



    postMessage(event) {
        const detail = event.detail;
        const url = detail.url;
        const data = detail.data;
        const method = detail.method;
        const abortController = new AbortController();
        const abortControllerTimeoutId = setTimeout(() => abortController.abort(), 30_000);


        console.log('postMessage',event);
        fetch(detail.url, {
            method: detail.method,
            body: detail.data,
            credentials: 'include',
            headers: {
                'X-Requested-With': 'XMLHttpRequest'
            },
            //redirect: 'error',
            signal: abortController.signal
        })
            .then(response => {
            if (response.ok) {
                console.log('postMessage: success', response);
                //TODO: CLEAR FORM
                this.postMessageResult(response.ok, response.status);


                //const h = response.headers.get('X-New-Messages-Other') ?? '';
                //if (h === 'true') this.notifyNewMessageOther();
                //if (response.status === 204) { console.info('response 204'); return; }
                //if (response.status === 200) return response.text().then(this.notifyNewMessageHtml.bind(this));

                if (response.status === 201) {
                    console.info('response 201');
                    return true;
                }

                //this.fetchChatOnce().then( () => console.info('postMessage: fetchChatOnce'));
                //return Promise.resolve(true);
                //return this.fetchChatOnce()

            } else {
                throw new Error(`ERROR HTTP: ${response.status} :: ${response?.statusText ?? 'Unknown error'}`, {
                cause: { status: response.status, statusText: response?.statusText ?? 'Unknown error' }
                });
            }
            //return response.ok;
        })
            .then(responseOk => {
                console.log('postMessage', responseOk);
                if(responseOk) {
                    setTimeout(() => this.fetchChatOnce('after_post_message').then( (r) => console.info('postMessage: done fetchChatOnce, R=',r)), 0);

                }
            })
            .catch(error => {
                console.error('postMessage: error', error)
                this.postMessageResult(false, error.cause.status);

            })
            .finally(() => {
                clearTimeout(abortControllerTimeoutId);
        });


        //

    }

    reactMessage(e){

        const reaction = e.detail.reaction;
        const url =    e.detail.url;
        const method = e.detail.method;

        const data = new URLSearchParams();
        data.append('reaction', JSON.stringify(reaction));

        fetch(url, { //this.fetchReactUrl
            method: method,
            credentials: 'include',
            headers: {
                'X-Requested-With': 'XMLHttpRequest',
//                'Content-Type': 'application/json',
                'Accept': 'application/json',
                'X-CSRF-Token': this.csrfToken
            },
            body: data
        }).then(response => {
            if (!response.ok) throw new Error(`${response.status}`);
            response.json().then(this.notifyNewMessageReaction.bind(this));
        }).catch(error => {
            console.error('reactMessage: ', error)
            this.notifyConnectionStatus('reactMessage', 'catch')
        });
    }


}


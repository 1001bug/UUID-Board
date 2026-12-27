import {SharedUI} from "./SharedUI.js";

export class ChatUi {
    constructor() {
        this.app = document.querySelector("body.app");
        this.msgArea = document.querySelector('.msg-area');
        this.notificationStack = this.msgArea.querySelector('.notification-stack');
        this.connectionStatus = document.querySelector('header .connection-status');
        this.connectionStatusSpinner = document.querySelector('header .connection-status svg');
        //this.refresh = document.querySelector('header .msg-btn.refresh');
        //this.tname = document.querySelector('header .chat-title');
        this.statusBar = document.querySelector('.progress-bar');
        this.homeBtn = document.querySelector('header .menu-home');

        const screenWidth = window.screen.width;
        const screenHeight = window.screen.height;

        this.oldSafari = typeof HTMLDialogElement === 'undefined' ||
            !CSS.supports('contain-intrinsic-size', '100px') || // Fails on Safari < 17
            /iPhone OS 15/.test(navigator.userAgent) ||
            ((screenWidth === 320 && screenHeight === 568) ||(screenWidth === 568 && screenHeight === 320))

        //320x568
        //document.querySelector('.msg-input-textarea-new').value = `oldSafari: ${oldSafari}`;
        //document.querySelector('.msg-input-textarea-new').value = `oldSafari: ${oldSafari}`;
        this.observer = new MutationObserver((mutations, observer) => {
            for (const mutation of mutations) {
                if(mutation.type !== 'attributes') return;

                /*
                // Отмена предыдущей анимации если есть
                if (header.getAnimations().length) {
                    header.getAnimations()[0].cancel();
                }
                */


                if (mutation.attributeName === 'data-type') {
                    const spinner = mutation.target.firstElementChild


                    if(spinner.style.display === 'block') return;

                    const curAnimation = spinner.getAnimations()
                    if (curAnimation.length) {
                        curAnimation[0].cancel();
                    }

                    const oldValue = mutation.oldValue;
                    const newValue = mutation.target.getAttribute(mutation.attributeName);
                    if(newValue === oldValue) return;

                    spinner.style.display = 'block';

                    const anim = spinner.animate(
                        [
                            { transform: 'rotate(0deg)' },
                            { transform: 'rotate(360deg)' }
                        ],
                        { duration: 1000, iterations: 2 }
                    );

                    anim.onfinish = () => {
                        spinner.style.display = 'none';
                    };
                }
                if (mutation.attributeName === 'data-time') {

                    if(this.statusBar.style.borderBottomColor !== '') return;

                    const curAnimation = this.statusBar.getAnimations()
                    if (curAnimation.length) {
                        curAnimation[0].cancel();
                    }


                    const anim = this.statusBar.animate(
                        [
                            { borderBottomColor: '', boxShadow: '' },
                            { borderBottomColor: 'rgb(48 166 50 / 90%)', boxShadow: 'rgb(48 166 50 / 40%) 0px 2px 4px' },
                            { borderBottomColor: '', boxShadow: '' }
                        ],
                        {
                            duration: 1500,
                            easing: 'ease-in-out',
                            fill: 'forwards'
                        }
                    );

                    anim.onfinish = () => {
                        this.statusBar.style.borderBottomColor = ''; // сброс инлайнового стиля
                    };
                }
                //console.log('mutation', oldValue, newValue , mutation);
            }
        });

        //this.observer.observe(this.connectionStatus, { attributes: true, attributeOldValue: true, attributeFilter: ['data-time', 'data-type'] });




        //setUP
        if (window.getSelection && document.createRange) {
            this.msgArea.addEventListener('touchstart',  this.msgAreaEvents, { passive: true });
        }
        this.msgArea.addEventListener('click',  e => this.msgAreaEvents(e));
        this.msgArea.querySelectorAll('div.msg')?.forEach(block => {
            this.formatMsg(block);
        })

        //replace with APPEND NEW MSG callback
        this.msgArea.addEventListener('prepended',  this.onPrepended);


        //events from Connector (online new msg, update for exising msg, update counter for reaction)
        this.app.addEventListener('newMessage', (e) => this.newMessage(e))
        this.app.addEventListener('newMessageOther', (e) => this.newMessageOther(e))
        this.app.addEventListener('replaceMessage', (e) => this.replaceMessage(e))
        this.app.addEventListener('updateReaction', (e) => this.updateReaction(e))

        this.app.addEventListener('newLog', (e) => this.newLog(e))


        this.app.addEventListener('newMessageLastCheck---off', (e) => this.updateLastFetch(e))

        this.app.addEventListener('overlayNotification', (e) => SharedUI.overlayNotification(this.notificationStack, e.detail))

        this.app.addEventListener('connectionStatus', (e) => SharedUI.updateConnectionStatus(this.statusBar,this.connectionStatusSpinner,this.notificationStack,e))


        setInterval( (p) => this.periodicRefresh(p), 30_000);


        //delay reset unread status of existed messages
        this.resetUnreadStatus([...this.msgArea.querySelectorAll('.msg.msg-unread ')]);

        //old refresh link
        //this.connectionStatus.addEventListener('click', e => e.currentTarget.innerText = this.getRelativeTime(e.currentTarget.dataset.time));


    }

    updateLastFetch(e) {
        console.log('!!!!! updateLastFetch',e.detail, e.detail.status, e.detail.type);
        //const d = new Date();
        //this.app.dataset.connectorLastUpdate = d
        this.connectionStatus.dataset.time = e.detail.time;
        //this.connectionStatus.querySelector('div').innerText = this.getRelativeTime(d);

    }
    newMessageOther(e) {
        console.log('newMessageOther',e);
        if(e.detail.other) {
            document.querySelector('svg.home-icon').classList.add('has-new')
        } else {
            document.querySelector('svg.home-icon').classList.remove('has-new')
        }
    }
    newMessage(e) {
        console.log('newMessage',e);
        const htmlFragment = e.detail.htmlFragment;

        const tempDiv = document.createElement('div');
        tempDiv.innerHTML = htmlFragment;

        tempDiv.querySelectorAll('.msg')?.forEach((e) => {this.formatMsg(e)})
        const newMsgs = [...tempDiv.querySelectorAll('.msg')];



        newMsgs.reverse().forEach( (msg) => {
            if (msg.id && this.msgArea.querySelector(`#${msg.id}`)) {
                console.warn('duplicate skipped:', msg.id);
            } else {
                this.msgArea.prepend(msg);
            }
        } )

        if(newMsgs.length > 0){
            //this.msgArea.prepend(...newMsgs);

            this.resetUnreadStatus(newMsgs);

            this.scrollFix("&#8681; New message &#8681;")

        }



        //insert new messages, reset timer to initial interval
        //this.msgArea.insertAdjacentHTML('afterbegin', htmlFragment);
        //newDelay = scheduleCheckIntervalSmall;
        //const prependedEvent = new Event('prepended');
        //this.msgArea.dispatchEvent(prependedEvent);
    }

    scrollFix(message) {
        //on old Safari scroll to new ALWAYS
        if(this.oldSafari){
                this.msgArea.scrollTop = -1;
                setTimeout(()=>{this.msgArea.scrollTop = 0;},0)
        } else { //on other dev: show "NEW MSG"
            if(this.msgArea.scrollTop !== 0){
                //this.msgArea.firstElementChild.scrollIntoView();


                //const height1 = this.msgArea.offsetHeight;
                //const height1a = this.msgArea.offsetTop;

                const msgAreaBottomLine = this.msgArea.offsetHeight + this.msgArea.offsetTop;
                const newMesgTopLine = this.msgArea.firstElementChild.offsetTop;
                //const height2 = this.msgArea.firstElementChild.offsetHeight;
                //const height2a = this.msgArea.firstElementChild.offsetTop;

                //const tmp1 = height1 + height1a
                //const tmp2 = height2 + height2a

                //const partVis = newMesgTopLine <= msgAreaBottomLine


                //const partVis = ms.top < (vp.height + vp.top)
                //console.log('partVis', newMesgTopLine, '<=', msgAreaBottomLine, partVis, 'scrollTop',this.msgArea.scrollTop);

                const ma = this.msgArea.getBoundingClientRect().bottom
                const ms = this.msgArea.firstElementChild.getBoundingClientRect().top;
                const partVis = ms <= ma
                console.log('partVis', ms, '<=', ma, partVis, 'scrollTop',this.msgArea.scrollTop, ms,ma);
                if(partVis){
                    this.msgArea.scrollTop = 0;
                } else {
                    this.overlayScrollBtn({message: message, obj: this.msgArea.firstElementChild})
                }


            }
        }
    }

    //replace only actions  !!!!
    //TODO: for future EDIT function need dedicated method to replace whole message on test for .content div
    replaceMessage(e) {
        console.log('replaceMessage',e);

        const htmlFragment = e.detail.htmlFragment;

        const tempDiv = document.createElement('div');
        tempDiv.innerHTML = htmlFragment;

        //tempDiv.querySelectorAll('.msg')?.forEach((e) => {this.formatMsg(e)})

        const newMsgs = [...tempDiv.querySelectorAll('.msg')];
        if(newMsgs.length > 0){
            const idx = newMsgs[0].dataset.index
            const target = this.msgArea.querySelector(`.msg[data-index="${idx}"]`)
            const existentActions = target.querySelector('.msg-actions');
            const newActions = newMsgs[0].querySelector('.msg-actions');

            if(existentActions){
                existentActions.replaceWith(newActions);
            } else {
                target.querySelector('.msg-time').before(newActions)
            }

        }
    }

    //update counter
    updateReaction(e){
        console.log('updateReaction',e);
        const detail = e.detail;

        const elm = this.msgArea.querySelector(`.msg[data-index="${detail.index}"]`)
        if(!elm) return;

        const elmAct = elm.querySelector(`.msg-action[data-action="${detail.action}"]`)
        if(elmAct){
            elmAct.querySelector('div').innerText = detail.new_value;
            elmAct.dataset.count = detail.new_value;
        }

    }



    resetUnreadStatus(msgs) {
        setTimeout(() => {
            msgs.forEach(msg => msg.classList.remove('msg-unread'));
        }, 15_000);
    }
    periodicRefresh(p) {
        //preview: OFF
        return;

        this.msgArea.querySelectorAll('.msg-time')?.forEach((elm) => {
            this.updateRelativeTime(elm);
        })

        switch (this.connectionStatus.dataset.type) {
            case 'fetch':
                if (this.connectionStatus.dataset.time) {
                    this.connectionStatus.dataset.timestamp = this.getRelativeTime(this.connectionStatus.dataset.time);
                    //this.connectionStatus.querySelector('div').innerText = this.getRelativeTime(this.connectionStatus.dataset.time)
                }
                break;
            case 'sse':
                this.connectionStatus.dataset.timestamp = this.getRelativeTime(this.connectionStatus.dataset.time);
                break;
            default:
                break;
        }

    }

    onPrepended(){
        //unhideAuthorId();
        const newMessages =  document.querySelectorAll('div.msg.left.msg-unread')
        if (newMessages.length == 0) return;

        newMessages.forEach(block => {
            this.formatMsg(block);
            //block.querySelectorAll('.noscript').forEach(elm => {
            //    elm.classList.remove('noscript');
            //});
        });
    }

    formatMsg(block){

        //const msgTime = block.querySelector('.msg-time');
        //if(msgTime) {
        //    this.updateRelativeTime(msgTime);
        //}

        if(block.dataset.inReplyTo) {
            const replyContent = block.querySelector('.msg-reply-text');
            if(replyContent) {
                replyContent.innerHTML = this.formatMiniMarkdown(replyContent.textContent);
            }

        }

        const content = block.querySelector('.content');
        if(!content) return;

        //external link has icon and modal warning window, same origin link - no
        if(content.innerText.startsWith('http') && !(/\s/.test(content.innerText.trim()))) {
            const url = new URL(content.innerText);
            //console.log(url.href);
            const link = document.createElement('a');
            link.href = url.href;
            link.innerText = url.origin;
            if(url.origin === window.location.origin) {
                link.innerHTML = link.innerText
            } else {
                link.innerHTML = link.innerText + '<svg style="width:14px;height:14px;display: inline;vertical-align: middle;margin-left: 2px;"><use href="#icon-external"></use></svg>';
                link.target = '_blank';
                link.rel = 'noopener noreferrer';
                link.addEventListener('click', (e) => {
                    if (!confirm("Open URL: "+url.href)) {
                        e.preventDefault();
                    }
                })
            }
            content.replaceChildren(link);

        } else {
            content.innerHTML = this.formatMiniMarkdown(content.textContent);
        }





    }
    formatMiniMarkdown (text) {

        const tempDiv = document.createElement('div');
        tempDiv.textContent = text;
        let safeHTML = tempDiv.innerHTML;

        // positive lookahead|lookbehind    \*(?=\S)[^*]+?(?<=\S)\*
        //REPLACE WITH THIS \*(?!\s)[^*]+?(?<!\s)\*
        // Negative lookahead  (?!\s)
        // Negative lookbehind (?<!\s)
        //iOS 15 PROBLEM!!!!
        //safeHTML = safeHTML.replace(/\*((?!\s)[^*]+?(?<!\s))\*/g, '<strong>$1</strong>');
        safeHTML = safeHTML.replace(/\*([^\s*]|[^\s*][^*]*?[^\s*])\*/g, '<strong>$1</strong>');
        //safeHTML = safeHTML.replace(/\*(.+?)\*/g, '<strong>$1</strong>');
        safeHTML = safeHTML.replace(/_(.+?)_/g, '<em>$1</em>');
        safeHTML = safeHTML.replace(/~(.+?)~/g, '<del>$1</del>');
        safeHTML = safeHTML.replace(/`([^`]+)`/g, '<code>$1</code>');

        //safeHTML = safeHTML.replace(/\|\|(.+?)\|\|/g, '<span data-action="unspoil" class="spoiler">$1</span>');
        safeHTML = safeHTML.replace(/\|\|(.+?)\|\|/g, (match, p1) =>
            `<span data-action="unspoil" data-orig="${p1}" class="spoiler">${'-'.repeat(p1.length)}</span>`
        );
        return safeHTML;
    }

    //rename to MODAL (replcae with DIALOGUE?


    overlayScrollBtn(detail) {

        //'scroll' event removes button before we got here
        document.body.querySelector('.scroll-btn')?.remove();

        const btn = document.createElement('div');
        btn.className = 'scroll-btn';
        //btn.textContent = message;
        //btn.innerHTML = detail?.message ?? 'Scroll back &#8681;';
        btn.innerHTML = '<svg><use href="#icon-scroll-down"></use></svg>'


        const tmp = this.msgArea.getBoundingClientRect()
        //const footerHeight = document.documentElement.clientHeight - tmp.bottom
        const bottomOffset = tmp.bottom

        btn.style.setProperty('--bottom-offset', `${bottomOffset}px`);


        btn.addEventListener('click', (e) => {
            setTimeout( () =>  {
                detail.obj.scrollIntoView({behavior: "smooth", block: "center", inline: "nearest"});
                }, 0);
            e.currentTarget.remove()
        })
        setTimeout( () => {
            this.msgArea.addEventListener('scroll', () => {
                btn.remove();
            }, {once: true});
        },1_000);
        document.body.appendChild(btn);

        setTimeout(() => {
            btn.classList.add('show');
        }, 0);

        //auto remove?
        setTimeout(() => {
            btn.classList.remove('show');
        }, 60_000);

    }

    msgActionTime(elm) {
        const localeOptions = {month: 'short', day: 'numeric',  hour: 'numeric', minute: '2-digit'};
        const localeOptionsShort = { hour: '2-digit', minute: '2-digit'};
        const serverTs = document.documentElement.dataset.timestamp;

        const t = elm.dataset.time ?? 0;

        if(!t) return;

        //elm.classList.remove('active');

        if((serverTs - t) >  43200) {
            elm.innerText = new Date(t  * 1000).toLocaleString('default', localeOptions )
        } else {
            elm.innerText = new Date(t  * 1000).toLocaleTimeString('default', localeOptionsShort )
        }


    }


    isVisibleFully(el, container) {
        const c = container.getBoundingClientRect();
        const r = el.getBoundingClientRect();
        return r.top >= c.top && r.bottom <= c.bottom;
    }

    msgAreaEvents (e) {

        //catch touch on text and return
        if (e.type === 'touchstart') {
            if(e.target.classList.contains("select-all")) {
                console.log('TOUCH ACTION SELECT ALL');


                const selection = window.getSelection();
                const range = document.createRange();
                range.selectNodeContents(e.target);
                selection.removeAllRanges();
                setTimeout( () => {

                    e.target.focus();
                    selection.addRange(range)
                },0);

            }
            return;
        }

        //regular buttons
        const elm = e.target.closest('[data-action]');
        if (!elm) return;



        const action = elm.dataset.action;


        console.log('clicked on message area', elm, action, e.type);
        if(action === 'none') {
            console.log('clicked on message area with ACTION NONE');
            document.querySelector('.dropdown-menu').classList.remove('open');
            return;
        }
        //if got some ACTION - prevent others events
        e.preventDefault();
        e.stopPropagation();

        const msgArea = e.currentTarget;

        //const idx = elm.dataset.index ?? -1;
        const idx = elm.closest('[data-index]')?.dataset?.index ?? -1;

        switch (action) {
/*            case 'properties':

                fetch(elm.href, {
                    method: 'GET',
                    credentials: 'include',
                    headers: {'X-Requested-With': 'XMLHttpRequest'}
                }).then(res => {
                        if (!res.ok)
                            throw new Error(`ERROR: ${res.status}`);
                        return res.text()
                    }).then( text => this.showProperties(text))
                    .catch((error) => {
                        console.error('fetchSome:', error)
                        SharedUI.overlayNotification(this.notificationStack, error)
                    });
                break;*/
            case 'dropdown':
                elm.classList.add('animated')
                if(e.target.classList.contains('pull'))
                    document.querySelector('.dropdown-menu').classList.toggle('open')
                else
                    document.querySelector('.dropdown-menu').classList.add('open')

                console.log('dropdown-menu OPEN');
                break;
            case 'time':
                this.msgActionTime(elm);
                break;
            case 'unroll':
                elm.parentElement.classList.remove('rolled');
                break;
            case 'unspoil':
                elm.outerHTML = elm.dataset.orig;
                break;
            case 'reply':
                const message = this.msgArea.querySelector(`.msg-area .msg[data-index="${idx}"]`)
                const name = message.querySelector('.msg-author > span').innerText;
                let html;

                //move HTML to InputForm class
                if(message.dataset.mediaType > 0){
                    html = `<div><svg class="icon32"><use href="#icon-media-type-${message.dataset.mediaType}"></use></svg></div><div><div class="msg-reply-author">${name}</div><div class="msg-reply-text">Media</div></div>`;
                } else {
                    const content = message.querySelector('.content').innerHTML;
                    html = `<div></div><div><div class="msg-reply-author">${name}</div><div class="msg-reply-text">${content}</div></div>`;
                }
                //document.querySelector(".input-area .msg-reply-block").innerHTML = html;
                //document.querySelector('input[name="reply-to"]').value = `${idx}`;
                //document.querySelector('textarea').focus();

                const replyToPayload = {
                    replyTo: idx,
                    name: name,
                    mediaType: message.dataset.mediaType,
                    content: message.dataset.mediaType === '0' ? message.querySelector('.content').innerHTML : ''
                };
                const replyToEvent = new CustomEvent("reply-to", {
                    detail: replyToPayload,
                    bubbles: false,
                    cancelable: true
                });
                this.app.dispatchEvent(replyToEvent);


                break;
            case 'scroll-to':
                //TODO: add GO-BACK button
                const srcMsgBlk = elm.closest('[data-in-reply-to]');
                const idxTo = srcMsgBlk.dataset.inReplyTo;
                const dstMsgBlk = this.msgArea.querySelector(`.msg[data-index="${idxTo}"]`);

                if(!dstMsgBlk){
                    console.log('scroll-to failed, element not found by idx')
                    break;
                }
                dstMsgBlk.classList.add('highlight');
                setTimeout( () =>  {dstMsgBlk.classList.remove('highlight')}, 2500);


                if (!this.isVisibleFully(dstMsgBlk, this.msgArea)) {
                    setTimeout( () =>  {dstMsgBlk.scrollIntoView({behavior: "smooth", block: "center",  inline: "nearest"});}, 0);
                    setTimeout( () =>  {
                        //INSIDE DELAY!!!!
                        //AFTER !!!! scroll completed test visibility of SRC (do wee need BACK btn?)
                        requestAnimationFrame(() => {
                            if (!this.isVisibleFully(srcMsgBlk, this.msgArea))
                                this.overlayScrollBtn({message: 'Go back', obj: elm})
                        })
                    }, 800); //works from 300mls

                }



                /*{
                    const scrollY = this.msgArea.scrollTop;
                    setTimeout( () =>  {
                        if(this.msgArea.scrollTop !== scrollY){
                            this.overlayScrollBtn({message: 'Go back', obj: elm})
                        }
                    }, 800);
                }*/

                break;
            case 'check':
            case 'thumb-up':
            case 'thumb-down':
            case 'satisfied':
            case 'dissatisfied':
                //TODO: delayed fetch, accumulate, then fetch. limit cnt to 10 on serverSide
                if(elm.closest('.msg').classList.contains('left')) {
                    //current value: elm.dataset.count
                    //plan to add: elm.dataset.countAdd


                    const newCnt = parseInt(elm.dataset.count, 10) + 1
                    const newAdd = parseInt(elm.dataset?.countAdd ?? '0', 10) + 1

                    elm.querySelector('div').innerText = `${newCnt}`;
                    elm.dataset.count = `${newCnt}`;
                    elm.dataset.countAdd = `${newAdd}`;


                    //elm.reactionEvent = reactionEvent;
                    if(elm.timeoutEvent) {
                        clearTimeout(elm.timeoutEvent);
                        //console.log('reaction event cancel');
                    }
                    elm.timeoutEvent = setTimeout( () => {
                        const form = elm.form
                        const data = JSON.parse(elm.value)
                        data.c = newAdd
                        const reactionPayload = {
                            reaction: data,
                            url: form.getAttribute('action'),
                            method: form.getAttribute('method')
                        };
                        const reactionEvent = new CustomEvent("new_reaction", {
                            detail: reactionPayload,
                            bubbles: false,
                            cancelable: true
                        });
                        elm.dataset.countAdd = '0';
                        this.app.dispatchEvent(reactionEvent);
                        console.log('reaction event', action, newCnt, reactionEvent);
                    }, 1000)


                }
                //TODO: on reply counter update?
                //if(elm.closest('.msg').classList.contains('left')) {
                //    updateRecord(idx, action).then( (r) => {
                //        elm.querySelector('div').innerText = r.newvalue;
                //        elm.dataset.count = r.newvalue;
                //    });
                //}
                break;
            case 'image-zoom':
                //elm.classList.toggle('cover');
                let startX = 0;
                let startY = 0;

                const overlay = document.createElement('div');
                overlay.className = 'overlay';

                const imgClone = elm.cloneNode();
                //imgClone.addEventListener('click', e => {
                //    e.preventDefault();
                //    //window.location.href = elm.src;
                //    window.open(elm.src, '_blank');
                //})


                //show zoom icon
                if (elm.naturalWidth > window.innerWidth || elm.naturalHeight > window.innerHeight) {
                    const zoomLink = document.createElement('a');
                    zoomLink.href = elm.src;
                    zoomLink.target = '_blank';
                    zoomLink.innerHTML = '<svg class="icon24" ><use href="#icon-image-full-screen"></use></svg>';
                    overlay.appendChild(zoomLink);
                }

                overlay.appendChild(imgClone);
                document.body.appendChild(overlay);


                overlay.addEventListener('click', () => {
                    e.preventDefault();
                    overlay.remove();
                });
                /*
                this.msgArea.addEventListener('scroll', () => {
                    overlay.remove();
                }, { once: true });
                */
                overlay.addEventListener("touchstart", (event) => {
                startY = event.touches[0].clientY;}, { passive: true });
                overlay.addEventListener("touchend", (event) => {
                    const endY = event.changedTouches[0].clientY;
                    if(Math.abs(startY-endY) > 100) overlay.remove();
                }, { passive: true });

                break;
            default:
                console.error('default UNKNOWN ACTION on: ', elm, action);
        }

    }

    getRelativeTime(date){
        const diff = (date - new Date()) / 1000
        const rtf = new Intl.RelativeTimeFormat('en',{
            style: "short",numeric: 'auto'
        })
        if (Math.abs(diff) < 60)
            return rtf.format(Math.round(diff), 'second')
        if (Math.abs(diff) < 3600)
            return rtf.format(Math.round(diff / 60), 'minute')
        if (Math.abs(diff) < 86400)
            return rtf.format(Math.round(diff / 3600), 'hour')
        return rtf.format(Math.round(diff / 86400), 'day')
    }

    updateRelativeTime(elm) {
        const t = elm.dataset.time ?? 0;
        if(!t) return;
        //elm.innerText = this.getRelativeTime(t * 1000); //NEW WAY
        elm.innerText = this.getRelativeTime(t);
    }

    newLog(e) {


        const htmlFragment = e.detail.htmlFragment;
        const tempDiv = document.createElement('div');
        tempDiv.innerHTML = htmlFragment;

        const newLogs = [...tempDiv.querySelectorAll('.log')];
        if(newLogs.length > 0) {
            this.msgArea.prepend(...newLogs);
        }


        //const htmlFragment = e.detail.htmlFragment;
        //this.msgArea.insertAdjacentHTML('afterbegin', htmlFragment);
        //if(window.scrollY) {
        //    this.overlayScrollBtn({message: "&#8681; New event &#8681;", obj: this.msgArea.firstElementChild})
        //}
        //requestAnimationFrame(() => {
        //});
        this.scrollFix("&#8681; New event &#8681;");

    }

    showProperties(htmlFragment) {

        if(!htmlFragment) return;
        const dialog = document.createElement('dialog');
        dialog.innerHTML = htmlFragment;
        dialog.addEventListener('click', (e) => {
            if (e.target === dialog) {
                dialog.close();
            }
        });
        dialog.addEventListener('close', () => {
            dialog.remove();
        });

        dialog.querySelectorAll('.hide').forEach(e => e.classList.remove('hide'));

        this.msgArea.appendChild(dialog);

        dialog.showModal();

    }



}




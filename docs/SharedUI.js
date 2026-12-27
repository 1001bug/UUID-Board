export class SharedUI {
    constructor() {

    }

    static turnJsOn(){
        if(SharedUI.checkFeatures()) document.documentElement.classList.replace('js-off', 'js-on')
    }
    static turnShareOn(){
        if(SharedUI.testShare()) document.documentElement.classList.remove('no-share')
    }
    //'button.action-share'
    static assignAction(){

        //assign listner to body
        //look for data-action

        //copy-text
        //copy-value
        //copy-href
        //copy-next

        //share-text
        //share-value

        //swap-text
        //swap-html

        //confirm-message

        //data-common-action="to-do"
        /*
        document.querySelectorAll('.action-share')?.forEach((e) => {
            e.addEventListener('click', SharedUI.actionShare)
        })
        document.querySelectorAll('.copy-me, .action-copy')?.forEach((e) => {
            e.addEventListener('click', SharedUI.actionCopy)
        })
        document.querySelectorAll('[data-confirm-message]')?.forEach((e) => {
            e.addEventListener('click', SharedUI.confirmAction)
        })
        document.querySelectorAll('[data-swap-text]')?.forEach((e) => {
            e.addEventListener('click', SharedUI.swapText)
        })
        document.querySelectorAll('[data-swap-html]')?.forEach((e) => {
            e.addEventListener('click', SharedUI.swapHtml)
        })
        */

        document.addEventListener('click', SharedUI.confirmOrCancel,  true) //fire first
        document.addEventListener('submit', SharedUI.confirmOrCancel, true) //fire first
        document.addEventListener('click', SharedUI.commonAction, true) //fire last




    }

    static commonAction(e) {
        const el = event.target.closest('[data-common-action]');
        if (!el) return;
        const action = el.dataset.commonAction;
        if (!action) return;

        e.preventDefault();
        e.stopPropagation();
        e.stopImmediatePropagation();

        console.log('Click on [data-common-action]',action, el);
        switch(action){
            case 'copy-text':
                SharedUI.actionClipboard(el, el.innerText)
                break;
            case 'copy-value':
                SharedUI.actionClipboard(el, el.value)
                break;
            case 'copy-href':
                SharedUI.actionClipboard(el, el.href)
                break;
            case 'copy-next':
                SharedUI.actionClipboard(el, el.nextElementSibling.innerText)
                break;

            case 'share':
                //button has attribute data-common-action="share"
                //button has attribute data-common-share-locator="some"
                //button has attribute data-common-share-title="Share title" or document.title used
                //any el has attribute data-common-share-target="some"
                const locator = el.dataset.commonShareLocator
                const shareTarget = document.querySelector(`[data-common-share-target="${locator}"]`)
                const value = shareTarget.value ?? shareTarget.href ?? shareTarget.innerText
                if(value) SharedUI.actionShare(el, value, el.dataset.commonShareTitle);
                break;

            case 'swap-text':
                [el.innerText, el.dataset.swapValue] = [el.dataset.swapValue, el.innerText];
                break;
            case 'swap-html':
                [el.innerHTML, el.dataset.swapValue] = [el.dataset.swapValue, el.innerHTML];
                break;

            case 'dialog':
                SharedUI.fetchToDialog(el.href)

                break;
            default:
                console.warning('Click on [data-common-action], UNKNOWN action value', action, el);
                break;

        }
    }


    static confirmOrCancel(e) {
        const target = e.target;
        //search in and out
        const el = target.closest('[data-confirm-text]')// || target.querySelector('[data-confirm-text]');
        if (el && !confirm(el.dataset.confirmText)) {
            e.preventDefault();
            e.stopPropagation();
            e.stopImmediatePropagation();
        }
    }

    static actionClipboard(target,value) {
        target.classList.add('copied');
        setTimeout(() => {target.classList.remove('copied');}, 1000);

        //const txt = target.value ?? target.innerText;
        navigator.clipboard.writeText(value).then(() => {
            console.log('Copied to clipboard!',value);
        });
    }

    static actionShare (target, value, title) {

        target.disabled = true
        console.log(`To share : ${value}`);


        const shareData = {
            title: title ?? document.title
        };
        if(value.startsWith('http'))
            shareData['url'] = value;
        else
            shareData['text'] = value;


        if (navigator.share && navigator.canShare(shareData)) {
            try {
                navigator.share(shareData).then(() => {
                    console.log('Shared successfully',shareData);
                })
            } catch (error) {
                if (error.name !== 'AbortError') {
                    console.error('Error sharing:', error);
                } else {
                    console.warn('Aborted sharing:', error);
                }
            }
            finally {
                target.disabled = false
            }
        } else {
            console.log('No share ability');
        }
    }

    //========================================

    static checkFeatures() {
        try {
            new Function("async (a = 0,) => a;");
            new Function("const a = 1; () => {};");
            return typeof Symbol !== 'undefined' && 'fetch' in window && 'classList' in document.documentElement && 'dataset' in document.documentElement;
        } catch (e) {
            return false;
        }
    }
    static testShare(){
        const shareData = {
            title: "title",
            url: "http://example.com/",
        };
        try {
            if (navigator.share && navigator.canShare(shareData)) {
                console.log('Can share');
                return true;
            } else {
                console.log('Cannot share');
            }
        } catch (e) {
            console.log('Cannot share!');
        }
        return false;
    }
/*
    static actionCopyOLD(event) {
        event.preventDefault();
        const target = event.currentTarget;

        target.classList.add('copied');
        setTimeout(() => {target.classList.remove('copied');}, 1000);

        const txt = target.value ?? target.innerText;
        console.log(`Copy : ${txt}`);
        navigator.clipboard.writeText(txt).then(() => {
            console.log('Copied to clipboard!');
        });
    }


    static confirmActionOLD (event){
        const target = event.currentTarget;
        const msg = target.dataset.confirmMessage ?? "Are you sure?";
        if (!confirm(msg)) {
            event.preventDefault();
        }
    }

    static swapTextOLD (event) {
        const target = event.currentTarget;
        const swapTo = target.dataset.swapText;
        target.dataset.swapText = target.innerText;
        target.innerText = swapTo;
    }

    static swapHtmlOLD (event) {
        const target = event.currentTarget;
        const swapTo = target.dataset.swapHtml;
        target.dataset.swapHtml = target.innerHTML;
        target.innerHTML = swapTo;
    }
*/
    //detail: {message: "Message", critical: true/false}
    static overlayNotification(notificationStack, detail) {
        const notifWrap = document.createElement('div');
        const notif = document.createElement('div');
        notif.innerHTML = detail.message;
        notifWrap.appendChild(notif);

        if(detail.critical) {
            notifWrap.classList.add('danger');
        }
        setTimeout(() => this.overlayNotificationDismiss(notifWrap), 5_000);
        notifWrap.addEventListener('click', () => this.overlayNotificationDismiss(notifWrap));

        notificationStack.appendChild(notifWrap);
    }
    static overlayNotificationDismiss(wrapper) {
        wrapper.classList.add('exiting');
        wrapper.addEventListener('animationend', () => wrapper.remove(), { once: true });
    }



    static spinAnimation(elm, iteration) {
        const curAnimations = elm.getAnimations();

        if (curAnimations.length) {
            curAnimations[0].cancel();
        }

        //elm.style.display = 'block';
        elm.style.opacity = '0.5';
        //elm.style['transition-delay']= '0.3s';

        const anim = elm.animate(
            [
                { transform: 'rotate(0deg)' },
                { transform: 'rotate(360deg)' }
            ],
            { duration: 800, iterations: iteration  } //, delay: 1000
        );

        anim.onfinish = () => {
            //elm.style.display = 'none';
            elm.style.opacity = '0';
            //elm.style['transition-delay']= '';
        };
    }
    static glowAnimation(elm) {
        const curAnimations = elm.getAnimations()
        if (curAnimations.length) {
            curAnimations[0].cancel();
        }


        const anim = elm.animate(
            [
                { borderBottomColor: '', boxShadow: '' },
                { borderBottomColor: 'rgb(48 166 50)', boxShadow: 'rgb(48 166 50 / 80%) 0px 2px 4px'},
                { borderBottomColor: '', boxShadow: '' }
            ],
            {
                duration: 2000,
                easing: 'ease-out',
                fill: 'forwards',
            }
        );

        anim.onfinish = () => {
            elm.style.borderBottomColor = ''; // сброс инлайнового стиля
            elm.style.boxShadow = '';
        };
    }

    static updateConnectionStatus(statusBar,connectionStatusSpinner,notificationStack,e) {
        //console.log('update connection status', e.detail.time, e.detail.status, e.detail.type, e);

        if(e.detail.type === 'sse') {
            const status = e.detail.status.toLowerCase();
            switch(status) {
                case 'ping':
                case 'new_join':
                case 'new_reaction':
                case 'new_message':
                case 'new_clear':
                case 'new_lock':
                case 'chat_created':
                case 'chat_locked':
                    //console.log('sse activity event - GREEN BAR', e);
                    SharedUI.glowAnimation(statusBar);
                    break;
                case 'connecting':
                    console.log('sse Connecting - start animation, set HOME BTN to GRAY');
                    statusBar.dataset.connection = '';
                    SharedUI.spinAnimation(connectionStatusSpinner, Infinity);
                    break;
                case 'online':
                    console.log('sse Online - end animation, set HOME BTN to BLUE');
                    statusBar.dataset.connection = 'sse';
                    SharedUI.spinAnimation(connectionStatusSpinner, 1);
                    break;
                case 'reconnecting':
                    console.log('sse Reconnecting - start animation, set HOME BTN to GRAY');
                    statusBar.dataset.connection = '';
                    SharedUI.spinAnimation(connectionStatusSpinner, Infinity);
                    break;
                case 'fetching':
                    console.log('sse Fetching - start animation, set HOME BTN to GRAY');
                    SharedUI.spinAnimation(connectionStatusSpinner, Infinity);
                    break;
                case 'fetching_done':
                    console.log('sse Fetching - start animation, set HOME BTN to GRAY');
                    SharedUI.spinAnimation(connectionStatusSpinner, 1);
                    break;
            }
        } else if (e.detail.type.toLowerCase() === 'fetch') {
            //console.log('fetch activity event - GREEN BAR, HOME BTN to YELLOW', e);
            statusBar.dataset.connection = 'fetch';
            SharedUI.spinAnimation(connectionStatusSpinner, 3);
            SharedUI.glowAnimation(statusBar);
        } else if (e.detail.type.toLowerCase() === 'catch') {
            SharedUI.overlayNotification(notificationStack, {message: `Connection failed (${e.detail.status})`, critical: true});
            statusBar.dataset.connection = 'catch';

        }


    }
    static fetchToDialog(url, target = document.body) {

        //preview: OFF
        //SharedUI.fetchHtmlFragment(url).then( htmlFragment => SharedUI.showDialog(target, htmlFragment))

        if(url.includes('help')) { document.querySelector('dialog.shared.mini-help').showModal()}
        else {document.querySelector('dialog.shared.properties').showModal()}

    }
    static fetchHtmlFragment(url) {
        return fetch(url, {
                    method: 'GET',
                    credentials: 'include',
                    headers: {'X-Requested-With': 'XMLHttpRequest'}
                })
            .then(res => {
                if (!res.ok)
                    throw new Error(`ERROR: ${res.status}`);
                return res.text()
            })
            .catch((error) => {
                console.error('fetchHtmlFragment:', error)
            });

    }
    static showDialog(target, htmlFragment){

    if(!htmlFragment || !target) {console.warn('showDialog params...',target, htmlFragment);return;}

    const dialog = document.createElement('dialog');
    dialog.classList.add('shared');
    const closeButtonHtml = '<form method="dialog" class="dialog-close js-only"><button><svg class="icon24" viewBox="0 0 24 24" fill="currentColor"><path d="M6.4,19L5,17.6L10.6,12L5,6.4L6.4,5L12,10.6L17.6,5L19,6.4L13.4,12L19,17.6L17.6,19L12,13.4L6.4,19Z"/></svg></button></form>';
    dialog.innerHTML = closeButtonHtml + htmlFragment;
    dialog.addEventListener('click', (e) => {
        if (e.target === dialog) {
            dialog.close();
        }
    });
    dialog.addEventListener('close', () => {
        dialog.remove();
    });
    target.appendChild(dialog);
    dialog.showModal();
    }
}//class


/*


document.querySelectorAll('button.action-copy').forEach((e) => {

        e.addEventListener('click', (e) => {
            e.preventDefault();
            const target = e.currentTarget;

            target.classList.add('copied');
            setTimeout(() => {target.classList.remove('copied');}, 1000);

            const link = target.value;
            console.log(`Copy : ${link}`);
            navigator.clipboard.writeText(link).then(() => {
                console.log('Copied to clipboard!');
            });
        })
    })


        document.querySelectorAll('button.action-share').forEach((e) => {

        e.addEventListener('click', async (e) => {
            e.preventDefault();
            const target = e.currentTarget;


            target.disabled = true

            const link = target.value;
            console.log(`To share : ${link}`);


            const shareData = {
                title: document.title,
                url: link
            };
            if (navigator.share && navigator.canShare(shareData)) {
                try {
                    // Open the native Apple Share sheet
                    const r = await navigator.share(shareData);
                    console.log('Shared successfully', r);
                } catch (error) {
                    if (error.name !== 'AbortError') {
                        console.error('Error sharing:', error);
                    } else {
                        console.warn('Aborted sharing:', error);
                    }
                }
                finally {
                    target.disabled = false
                }
            } else {
                console.log('No share ability');
            }
        })
    })

    //confirmation dialog - set message in data-* attr field and make this universal
       document.querySelector('form.delete-all').addEventListener('submit', async (e) => {
        if (!confirm("Delete ALL messages?")) {
            e.preventDefault();
        }
    });

//universal swap
    document.querySelector('div.footer-about > .name').addEventListener('click', async (e) => {
        const swap = e.currentTarget.dataset.swap;
        e.currentTarget.dataset.swap = e.currentTarget.innerHTML;
        e.currentTarget.innerHTML = swap;

    });

 */

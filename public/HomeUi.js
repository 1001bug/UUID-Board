import {SharedUI} from "./SharedUI.js";

export class HomeUi {
    constructor(connectorInstance) {
        this.connector = connectorInstance;
        this.wordList = null;
        this.wordSet = null;

        this.app = document.querySelector("body");
        this.chatListArea = document.querySelector('.menu3');
        this.notificationStack = this.app.querySelector('.notification-stack');
        this.connectionStatus = document.querySelector('header .connection-status');
        this.connectionStatusSpinner = document.querySelector('header .connection-status svg');
        this.statusBar = document.querySelector('.progress-bar');

        this.popMenuWrap = this.app.querySelector('.pop-menu-wrap')
        this.popMenu = this.app.querySelector('.pop-menu')




        this.app.querySelector('.menu3').addEventListener('click', this.menu3Events.bind(this));
        this.app.querySelector('.menu3').addEventListener('mousedown', this.menu3Focus.bind(this));

        this.app.querySelector('form.import textarea').addEventListener('input', this.import_field_input.bind(this));
        this.app.querySelector('form.import textarea').addEventListener('focus', this.import_field_load_dic.bind(this));


        //what for???
        //window.addEventListener('scroll', () => {document.activeElement.blur()});


        this.app.querySelector('form.import').addEventListener('submit', this.importConfirm.bind(this));

        this.popMenuWrap.addEventListener('click', this.popMenuWrapClick.bind(this));
        this.popMenu.addEventListener('click', this.popMenuClick.bind(this));

        window.addEventListener('pageshow', this.onPageShow.bind(this) );

        this.highlightLastChat('onLoad')




        this.app.addEventListener('overlayNotification', (e) => SharedUI.overlayNotification(this.notificationStack, e.detail))
        this.app.addEventListener('connectionStatus', (e) => SharedUI.updateConnectionStatus(this.statusBar,this.connectionStatusSpinner,this.notificationStack,e))



        this.app.addEventListener('replaceOneChat', this.replaceOneChat.bind(this) );
        this.app.addEventListener('replaceAllChats', this.replaceAllChats.bind(this) );



    }


    replaceAllChats(e){
        const htmlFragment = e.detail.htmlFragment;

        const tempDiv = document.createElement('div');
        tempDiv.innerHTML = htmlFragment;

        //tempDiv.querySelectorAll('.row')

        const newRows = [...tempDiv.querySelectorAll('.row')];
        if(newRows.length > 0){
            this.chatListArea.innerHTML = '';
            this.chatListArea.prepend(...newRows);
        }
        this.highlightLastChat('onReplaceAllChats');
    }

    replaceOneChat(e) {
        const htmlFragment = e.detail.htmlFragment;

        const block = document.createElement('div');
        block.innerHTML = htmlFragment;
        const newRow = block.querySelector('.row');
        if(!newRow) return;

        const threadId = newRow.dataset.threadId;
        const target = this.app.querySelector(`.row[data-thread-id="${threadId}"]`)
        if(!target) return;

        target.replaceWith(newRow)
        this.highlightLastChat('onReplaceOneChats');

        //row.replaceWith(newRow);
    }
    popMenuWrapClick(e){
        if(e.target === e.currentTarget) {
            e.preventDefault();
            e.currentTarget.classList.toggle("open");
        }
    }
    popMenuClick(e){
        const w = this.app.querySelector('.pop-menu-wrap');
        if(w.style.getPropertyValue('top') === ''){
            const headerBottom = document.querySelector('header').getBoundingClientRect().bottom
            w.style.setProperty('top', headerBottom + 'px');
        }
        w.classList.toggle('open')

    }


    onPageShow(e){
        if (e.persisted) {
            console.log('Page loaded from the back/forward cache.');
            this.highlightLastChat('onPageShow')
        } else {
            console.log('Page loaded for the first time.');
        }
    }


    importConfirm(e){
        console.log('Import');
        const field = e.currentTarget.querySelector('textarea');

        if (!field.value.trim().includes(' ')) return;

        const unknownWords = field.value
            .toLowerCase()
            .trim()
            .split(/\s+/)
            .filter(Boolean)
            .filter(word => !this.wordSet.has(word));
        if (unknownWords.length > 0) {
            e.preventDefault();
            e.currentTarget.querySelector('.error-message').innerText = 'Unknown words: ' + unknownWords.join(' ');
        }
    }
/*
    detailConfirm(e){
        const name = e.submitter.name;
        const type = e.submitter.value;
        if (name.startsWith('reset') && !confirm(`Are you sure you wanna ${type}?`)) {
            e.preventDefault();
        }
    }
    generalConfirm(e){
        if(!e.submitter.name.includes('delete'))return;

        if (!confirm("Are you sure?")) {
            e.preventDefault();
        }
        document.activeElement.blur();
    }
*/
    highlightLastChat(source) {
        const lastThreadId = sessionStorage.getItem("lastThreadId");
        if(lastThreadId){
            console.log('lastThreadId to highlight: ', lastThreadId, source);
            document.querySelector(`.row[data-thread-id="${lastThreadId}"]`)?.classList.add('last-read');

        }
    }
    import_field_load_dic(){
        if(this.wordList) return;


        const url = document.documentElement.dataset.urlWordList;

        this.connector.fetchWords(url).then(res => {
            console.log('wordlist len:', res.wordlist.length)
            this.wordList = res.wordlist;
            this.wordSet = new Set(this.wordList);
            document.querySelector('.candidates').innerText = 'Word list loaded';
            SharedUI.overlayNotification(this.notificationStack, {message: "Word list loaded", critical: false});
        }).catch(err => {
            console.error('Fetch wordlist error:', err)
            SharedUI.overlayNotification(this.notificationStack, {message: "Server connection failed", critical: true});
        });
    }
    import_field_input(evnt) {

        if (!this.wordList || this.wordList.length == 0) return;

        const field = evnt.target;
        const hint = document.querySelector('.candidates');
        if (evnt.data === ' ') {
            hint.innerText = '';
            return;
        }
//append mode only - act only when adding to end of textearea (adding symbols to end, not start or middle)
        if (field.selectionStart != field.value.length) return;
        if (evnt.inputType !== 'insertText') return;

        const lastWord = /\b\S+$/g;
        const found = field.value.match(lastWord);
        console.log('Import field last word:', evnt, found, field.selectionStart);
        if (found) {
            const v = found[0].toLowerCase();
            const candidates = this.wordList.filter(w => w.startsWith(v)).slice(0, 10);
            console.log('Import candidates:', candidates);
            if (candidates.length > 0) {
//hint.innerText = candidates.join(' ')
                hint.innerHTML = candidates.map(t => t.replace(new RegExp('^' + v), `<b>${v}</b>`)).join(' ')

            } else {
                hint.innerText = '';
            }
            if (candidates.length == 1) {
                console.log('Replace with candidate:', candidates[0]);
                field.value = field.value.replace(lastWord, candidates[0] + ' ');
                hint.innerText = '';
            }
        }
    }

    /*showExport(htmlFragment) {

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

        document.querySelector('.menu3').appendChild(dialog);
//document.body.appendChild(dialog);

        dialog.showModal();

    }*/

    menu3Focus (e) {
        if (e.target.closest('.submenu')) {
            console.log('menu3 submenu focus magic');
            e.preventDefault();
        } else {
            const sm = e.target.closest('.submenu-focus');
            if (sm === document.activeElement) {
                console.log('menu3 submenu-focus focus magic');
                e.preventDefault();
                sm.blur()
            }
        }
    }
    menu3Events (e) {
//regular buttons
        const target = e.target.closest('[data-action]');
        if (!target) return;

        const action = target.dataset.action;


        console.log('clicked on menu3 area',e.target, e.type, target, action);
        if (action === 'none') {
            console.log('clicked on area with ACTION NONE');
            return;
        }
//if got some ACTION - prevent others events
        e.preventDefault();
        e.stopPropagation();

        const menuArea = e.currentTarget;

        /*
        data-url-export
        data-url-rename
        data-url-signed
        data-thread-id

        delete
         */
        switch (action) {
            case 'chat-open':
                const chatUrl = target.querySelector('.chat-url')
                //console.log('chat-open ::: e.currentTarget',e.currentTarget,'e.target',e.target)
                window.location.href = chatUrl.href
                break;
            case 'rename':
                document.activeElement.blur();
                const renamer = target.closest('[data-thread-id]').querySelector('details')
                renamer.toggleAttribute('open')
                break;
            case 'copy-link':
                SharedUI.actionClipboard(target, target.closest('[data-url-signed]').dataset.urlSigned)
                setTimeout(() => {
                    document.activeElement.blur();
                }, 400);
                break;
            case 'share-link':
                document.activeElement.blur();

                const urlToShare = target.closest('[data-url-signed]').dataset.urlSigned;
                const nameToShare = target.closest('[data-thread-name]').dataset.threadName;
                SharedUI.actionShare(target, urlToShare, nameToShare);
                break;
            case 'about':
                document.activeElement.blur();
                const urlExport = target.closest('[data-url-about]').dataset.urlAbout;
                SharedUI.fetchToDialog(urlExport);


                break;
            case 'blur':
                setTimeout(() => {
                    document.activeElement.blur();
                }, 500);
                break;
            default:
                console.error('Unknown action', action);
        }
    }



}//class

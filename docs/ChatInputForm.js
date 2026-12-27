export class ChatInputForm {
    constructor() {
        this.app = document.querySelector("body.app");
        this.inputArea = document.querySelector(".input-area");
        this.buttonSubmit = document.querySelector('form.input-area-form button[name="default-submit"]');

        this.frm = document.querySelector('form.input-area-form');
        this.status = document.querySelector('div.status');
        this.replyToBlock = document.querySelector(".input-area .msg-reply-block");
        this.replyToInput = document.querySelector('input[name="reply-to"]');
        this.progressBar = document.querySelector('.progress-bar');
        this.charCounter = document.querySelector('.input-text > .char-counter');
        this.charCounterViz = document.querySelector('.input-text > .char-counter-viz');

        this.fieldAttachImage = document.querySelector('input[type="file"]');
        this.buttonAttachImage = document.querySelector('.msg-btn.attach-img');
        this.buttonCancelImage = document.querySelector('.input-image > .msg-btn.cancel');

        //attach-audio
        this.buttonAudioRecStart = document.querySelector('.msg-btn.attach-audio'); //done
        this.buttonAudioRecStop = document.querySelector('.input-audio-rec > .msg-btn.stop'); //done
        this.buttonAudioCancel = document.querySelector('.input-audio-rec > .msg-btn.cancel');
        this.buttonAudioCancel2 = document.querySelector('.input-audio-play > .msg-btn.cancel2');

        this.progressAudio = document.querySelector('.input-audio-rec progress');
        this.progressTimer = document.querySelector('.input-audio-rec .timer');
        this.playerAudio = document.querySelector('.input-audio-play > audio');

        this.audioBlockPayback = document.querySelector('.msg-audio.payback');
        this.audioBlockRecording = document.querySelector('.msg-audio.recording');

        this.inputForms = document.querySelector('.input-forms');

        this.mediaRecorder = null;
        this.chunks = [];
        this.stream = null;


        this.textarea = document.querySelector('textarea.msg-input-textarea-new');

        this.app.addEventListener('reply-to', (e) => this.inReplyTo(e))
        //this.app.addEventListener('reaction', (e) => this.newMessage(e))


        //this.inputToTextarea(this.frm, this.textarea)

        this.replyToBlock.addEventListener('click', () => this.inReplyToReset() );

        this.imgAttached = this.app.querySelector('.input-image > img');
        this.imgAttachedDscr = this.app.querySelector('.input-image > div');



        this.playerAudio.addEventListener('loadedmetadata', () => this.onLoadedMetadata());
        this.buttonAudioCancel.addEventListener('click', (e) => this.onButtonAudioCancel(e));
        this.buttonAudioCancel2.addEventListener('click', (e) => this.onButtonAudioCancel2(e));
        this.buttonAudioRecStop.addEventListener('click', (e) => this.onButtonAudioRecStop(e));
        this.buttonAudioRecStart.addEventListener('click', (e) => this.onButtonAudioRecStart(e));
        this.buttonAttachImage.addEventListener('click', (e) => this.onButtonAttachImage(e));
        this.buttonCancelImage.addEventListener('click', (e) => this.onButtonCancelImage(e));
        this.fieldAttachImage.addEventListener('change', (e) => this.onFieldAttachImage(e));
        this.frm.addEventListener('reset', () => this.onFormReset());
        this.frm.addEventListener('submit', async (e) => this.onFormSubmit(e));
        this.textarea.addEventListener('input', (e) => this.onTextareaInput(e));
        this.textarea.addEventListener('keydown', (e) => this.onTextareaKeyDown(e));
        this.textarea.addEventListener('paste', e => this.onPaste(e));



        this.app.addEventListener('post_new_message_result', this.onFormSubmitResult.bind(this));
    }


    showNotification(message,critical) {
        const nEvent = new CustomEvent("overlayNotification", {
            detail: {message,critical},
            bubbles: false,
            cancelable: true
        });
        this.app.dispatchEvent(nEvent);
    }

    inReplyToReset() {
        this.replyToBlock.innerHTML = '';
        this.replyToInput.value = '';
    }

    inReplyTo(e) {
        console.log('ReplyTo',e);
        const detail = e.detail;
        //move HTML to InputForm class
        if(detail.mediaType > 0){
            this.replyToBlock.innerHTML = `<div><svg class="icon32"><use href="#icon-media-type-${detail.mediaType}"></use></svg></div><div><div class="msg-reply-author">${detail.name}</div><div class="msg-reply-text">Media</div></div>`;
        } else {
            this.replyToBlock.innerHTML = `<div></div><div><div class="msg-reply-author">From:&nbsp;${detail.name}</div><div class="msg-reply-text">${detail.content}</div></div>`;
        }
        this.replyToInput.value = detail.replyTo;
        //document.querySelector(".input-area .msg-reply-block").innerHTML = html;
        //document.querySelector('input[name="reply-to"]').value = `${idx}`;
        //document.querySelector('textarea').focus();
    }

    inputToTextarea(frm, textarea){
        document.querySelector('.input-no-script').remove();
        this.textarea.name = 'content';
    }
    switchInputForms(name){
        //reset?
        this.inputForms.dataset.mode = name;
    }

    onPaste(e) {

        //test for SRV chat before I know paste TYPE
        if(document.documentElement.dataset.isServiceChat === "1") {
            //showNotification('Image in SRV chat not supported', false);
            return;
        }
        if(this.textarea.value.length > 0) {
            console.warn('Cannot combine text and picture')
            return;
        }
        const items = e.clipboardData.items;

        if(items.length > 1) console.warn('paste, many items', items.length);

        const validTypes = new Set(['image/jpeg','image/png','image/webp']);

        for (let item of items) {

            if(validTypes.has(item.type)) {
                e.preventDefault();
                this.frm._pasteImage = null;
                this.fieldAttachImage.value = '';
                //iconPasteImage.classList.add('hide');

                const image = item.getAsFile();
                console.log('attached image', image, item, item.type, image.size);
                //STD nginx limit is 1M
                if(image.size > document.documentElement.dataset.imageSizeLimit) {
                    this.showNotification('Too big', true);
                } else {
                    //iconPasteImage.querySelector('span').innerText = image.name;
                    //iconPasteImage.classList.remove('hide');
                    this.frm._pasteImage = image;

                    //const ui = document.querySelector('.input-image');
                    //const img = ui.querySelector('img');
                    //const txt = ui.querySelector('div');
                    this.imgAttached.src = URL.createObjectURL(image);
                    this.imgAttachedDscr.innerText = image.name;
                    this.switchInputForms('image')

                }
                //end on first good image
                return;
            }
        }
    }
    fixInputField (arg){
        let elm;
        if (arg instanceof Event) {
            elm = arg.currentTarget
        } else {
            elm = arg
        }

        elm.style.height = '0px';
        const currentScrollHeight = elm.scrollHeight;
        const cssMaxHeight = parseFloat(window.getComputedStyle(elm).maxHeight);
        if (currentScrollHeight > cssMaxHeight) {
            elm.style.overflow = 'auto';
        } else {
            elm.style.overflow = 'hidden';
        }
        const height = currentScrollHeight + 'px';
        elm.style.height = height;
        return height;
    };

    onLoadedMetadata(){
        console.log('loadedmetadata',this.playerAudio.currentTime);
        this.playerAudio.currentTime = 1e101;
        this.playerAudio.addEventListener('timeupdate', () => {
            console.log('timeupdate!');
            this.playerAudio.currentTime = 0;
        }, { once: true });
    }


    onButtonAudioCancel(e){
        e.preventDefault();
        if(this.mediaRecorder) {
            this.mediaRecorder.onstop = null;
            this.mediaRecorder.pause();
            this.mediaRecorder.stop();
        }

        this.stream?.getTracks().forEach(t => t.stop());

        this.frm._audioBlob = null;
        if(!this.playerAudio.paused)this.playerAudio.pause();
        this.switchInputForms('text')
    }


    onButtonAudioCancel2(e){
        e.preventDefault();
        this.frm._audioBlob = null;
        if(!this.playerAudio.paused) this.playerAudio.pause();
        this.switchInputForms('text')
    }


    onButtonAudioRecStop(e) {
        e.preventDefault();
        this.mediaRecorder?.stop();
        this.stream?.getTracks().forEach(t => t.stop());
    }


    onButtonAudioRecStart(e) {
        e.preventDefault();
        if(document.documentElement.dataset.isServiceChat  === "1") {
            this.showNotification('Audio in SRV chat not supported', false);
            return;
        }

        if(this.mediaRecorder) {
            this.mediaRecorder.onstop = null;
            this.mediaRecorder.stop();
        }
        this.stream?.getTracks().forEach(t => t.stop());
        this.chunks = [];

        const mimeType = [
            'audio/webm;codecs=opus',
            'audio/webm',
            'audio/mp4;codecs=opus',
            'audio/mp4',
        ].find(t => MediaRecorder.isTypeSupported(t)) || '';

        if (!mimeType) {
            console.error('mimeType not supported');
            return;
        }





        navigator.mediaDevices
            //.getUserMedia({ audio: true })
            .getUserMedia({
                audio: {
                    echoCancellation: false,
                    noiseSuppression: true,
                    autoGainControl: true,
                    channelCount: 1,
                    sampleRate: 48000
                }
            })
            .then((strm) => {

                const start = Date.now();
                const durationMax = document.documentElement.dataset.audioLengthLimit;
                let durationTicker;

                this.stream = strm;
                this.mediaRecorder = new MediaRecorder(strm,{ mimeType });

                this.mediaRecorder.ondataavailable = e => this.chunks.push(e.data);
                this.mediaRecorder.onpause = () => {
                    clearInterval(durationTicker);
                };
                this.mediaRecorder.onstop = () => {
                    clearInterval(durationTicker);
                    const blob = new Blob(this.chunks, { type: mimeType });
                    if(blob.size > document.documentElement.dataset.audioSizeLimit) {
                        this.showNotification('Audio too big', true);
                    } else {
                        this.frm._audioBlob = blob;
                        const audioURL = URL.createObjectURL(blob);
                        this.playerAudio.src = audioURL;
                        this.switchInputForms('audio-play');
                    }

                    this.chunks = [];

                };
                this.mediaRecorder.onstart = () => {
                    this.progressAudio.value = 0;
                    this.switchInputForms('audio-rec');


                    durationTicker = setInterval(() => {

                        const limit = durationMax * 1000;
                        const now = Date.now();
                        const elapsed = now - start;
                        const progress = Math.floor(elapsed / 1000);

                        this.progressAudio.value = progress;
                        this.progressTimer.innerText = `${String(progress).padStart(2, '0')}/${String(durationMax).padStart(2, '0')}s`;


                        if (progress >= durationMax) {
                            this.mediaRecorder.stop();
                            clearInterval(durationTicker);
                        }
                    }, 500);
                    console.log('audio rec started');
                }

                this.mediaRecorder.start();

            });
    }//onButton rec start


    onButtonAttachImage(e) {
        e.preventDefault();
        if(document.documentElement.dataset.isServiceChat  === "1") {
            this.showNotification('Image in SRV chat not supported', false);
            return;
        }
        this.fieldAttachImage.click();
    }


    onButtonCancelImage(e) {
        e.preventDefault();
        this.frm._pasteImage = null;
        this.fieldAttachImage.value = '';
        this.switchInputForms('text')
    }


    onFieldAttachImage(e) {
        const file = e.target.files[0];
        if (file) {
            console.log('File with image:', file, file.size);
            if(file.size > document.documentElement.dataset.imageSizeLimit) {
                this.showNotification('Too big', true);
                return;
            }
            this.frm._pasteImage = file;
            //const ui = document.querySelector('.input-image');
            //const img = ui.querySelector('img');
            //const txt = ui.querySelector('div');
            this.imgAttached.src = URL.createObjectURL(file);
            this.imgAttachedDscr.innerText = file.name;
            this.switchInputForms('image')

            //iconPasteImage.querySelector('span').innerText = file.name;
            //iconPasteImage.classList.remove('hide');
            //msgBlock.classList.add('focused');
        } else {
            this.frm._pasteImage = null;
            this.fieldAttachImage.value = '';
            //iconPasteImage.classList.add('hide');
        }
    }


    onFormReset() {
        setTimeout(() => {
            const inputEvent = new Event('input', {
                bubbles: true,
                cancelable: true
            });
            this.textarea.dispatchEvent(inputEvent);
        }, 0);
    }



    onFormSubmitResult(e) {
        console.log('onFormSubmitResult',e);

        this.inputArea.inert = false;
        this.inputArea.classList.remove('locked')

        if(e.detail.responseOk){
            //clear form
            this.frm.reset()
            this.frm._pasteImage = null;
            this.frm._audioBlob = null;
            this.inReplyToReset()
            this.switchInputForms('text')
        } else if(e.detail.responseStatus === 403) {
            this.showNotification('Locked', true);
        } else {
            //leave form as is, warn
            this.showNotification('Send failed', true);
        }
    }
    //TODO: set lock status on submit
    //container.inert = true;
    //pointer-events: none;
    //filter: blur(2px);
    onFormSubmit(e) {
        console.log('onFormSubmit');
        e.preventDefault();

        //lock input-area


        let data;
        //FormData format is heavy for simple text strings
        const formData = new FormData(this.frm);
        const mode = this.inputForms.dataset.mode;

        if(mode === 'image' && this.frm._pasteImage) {
            console.log('onFormSubmit: image mode');
            formData.append('image', this.frm._pasteImage);
            data = formData;
        } else if(mode === 'audio-play' &&  this.frm._audioBlob) {
            console.log('onFormSubmit: audio mode');
            const type = this.frm._audioBlob.type;
            const ext = type.includes('mp4') ? 'mp4' : 'webm';
            formData.append('audio', this.frm._audioBlob, 'audio.'+ext);
            data = formData;
        }  else if (mode === 'text' && this.textarea.value.trim().length > 0){
            console.log('onFormSubmit: text mode');
            data = new URLSearchParams(formData);
        } else {
            console.log('onFormSubmit: nothing to send');
            return;
        }

        this.inputArea.inert = true;
        this.inputArea.classList.add('locked')

        const url = this.frm.action;
        const  method = this.frm.method;
        const postEvent = new CustomEvent("post_new_message", {
            detail: {url,data,method},
            bubbles: false,
            cancelable: true
        });
        this.app.dispatchEvent(postEvent);


    }

    //textare.addEventListener('input', (e) => onTextareaInput(e));
    onTextareaInput(e) {
        const height =  this.fixInputField(e);
        const t = e.currentTarget;
        const curLen = t.value.length;
        const maxLen = t.maxLength;


        if(curLen == 0) {
            this.textarea.parentElement.classList.remove('expand')
        } else if( ! this.textarea.parentElement.classList.contains('expand')) {
            if(curLen > 20) {
                this.textarea.parentElement.classList.add('expand')
            } else if(e.inputType === "insertLineBreak") {
                this.textarea.parentElement.classList.add('expand')
            }
        }

        if(! this.textarea.parentElement.classList.contains('expand')) return;

        const remaining = maxLen - curLen;
        const prs = Math.min(remaining / maxLen, 1);

        this.charCounter.innerText = `${curLen}/${maxLen}`;
        //const prs = Math.floor(t.value.length/t.maxLength*100);
        //te2.parentElement.querySelector('div.prs').style.height = `${prs}%`;

        //SVG
        const circle = this.charCounterViz.querySelector('circle:nth-child(2)');
        const radius = circle.getAttribute('r');
        let strokeDasharray = circle.getAttribute('stroke-dasharray')
        if( strokeDasharray === '0'){
            strokeDasharray = Math.PI * 2 * radius;
            circle.setAttribute('stroke-dasharray',strokeDasharray)
        }

        circle.setAttribute('stroke-dashoffset', (strokeDasharray * ( prs)).toFixed(10));
        if(prs < 0.25 ) {
            this.charCounterViz.classList.add('exceed')
        } else {
            this.charCounterViz.classList.remove('exceed')
        }

        const rot = (180 * prs - 90).toFixed(2)
        circle.setAttribute('transform',`rotate(${rot})`)




    }

    //textarea.addEventListener('keydown', (e) => onTextareaKeyDown(e));
    onTextareaKeyDown(e) {
        if(e.key === 'Enter' && !e.shiftKey) {
            e.preventDefault(); //cancel wrap on Enter
            this.buttonSubmit.click();
        }
    }

}




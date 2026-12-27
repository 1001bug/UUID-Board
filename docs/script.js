import { ChatUi } from './ChatUi.js';
import { ChatInputForm } from './ChatInputForm.js';
import {ChatConnector} from "./ChatConnector.js";
import {SharedUI} from "./SharedUI.js";

console.log(`
%c PRIVATE PORTAL %c AUTHORIZED ACCESS ONLY %c 
This system is for authorized internal use only. Unauthorized access is prohibited.
If you are not a member of the organization, please exit this page immediately.
By continued use of the portal you imply acceptance of the current Terms of Service and Privacy Policy.  
`,
    "background: #f59e0b; color: #3b82f6; padding: 5px 10px; border-radius: 4px 0 0 4px; font-weight: bold;",
    "background: #ef4444; color: white; padding: 5px 10px; border-radius: 0 4px 4px 0;",
    "background: white; color: #3b82f6; font-weight: bold;");



if(SharedUI.checkFeatures()){
    SharedUI.turnShareOn()
    SharedUI.turnJsOn()
    SharedUI.assignAction()

    const ui = new ChatUi();
    const inputForm = new ChatInputForm();
    //const connector = new ChatConnector();

    //connector.setupConnection();

    sessionStorage.setItem("lastThreadId", document.documentElement.dataset.threadId);

}



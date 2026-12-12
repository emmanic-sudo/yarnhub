import { supabase } from "./yarnhub-client.js?v=20261212-shared-client";
import { mountShoutNotifications } from "./shout-notifications.js?v=20261211-unified2";

const {data,error}=await supabase.auth.getSession();if(error||!data?.session){location.replace("index.html");throw new Error("Sign in to view notifications.");}
await mountShoutNotifications(supabase,data.session);

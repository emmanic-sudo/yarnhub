import { supabase } from "./yarnhub-client.js?v=20261213-online-grace";
import { mountShoutNotifications } from "./shout-notifications.js?v=20261220-football";

const {data,error}=await supabase.auth.getSession();if(error||!data?.session){location.replace("index.html");throw new Error("Sign in to view notifications.");}
await mountShoutNotifications(supabase,data.session);

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.0";
import { mountShoutNotifications } from "./shout-notifications.js?v=20261211-unified2";
const supabase=createClient("https://ylikssojlqsbgrglcrdr.supabase.co","sb_publishable_qN2Ng37dRJe5Bt1wraRQfA_2_FMIekA");
const {data,error}=await supabase.auth.getSession();if(error||!data?.session){location.replace("index.html");throw new Error("Sign in to view notifications.");}
await mountShoutNotifications(supabase,data.session);

(function(){
 "use strict";
 var originalOpen=XMLHttpRequest.prototype.open;
 var originalSend=XMLHttpRequest.prototype.send;
 XMLHttpRequest.prototype.open=function(method,url){
  this.__yhSignup=String(url||"").indexOf("/auth/v1/signup")!==-1;
  return originalOpen.apply(this,arguments);
 };
 XMLHttpRequest.prototype.send=function(body){
  if(this.__yhSignup){
   var requestData={};
   try{requestData=JSON.parse(body||"{}");}catch(e){}
   var username=requestData.data&&requestData.data.username?String(requestData.data.username):"";
   this.addEventListener("load",function(){
    if(this.status<200||this.status>=300)return;
    var result={};
    try{result=JSON.parse(this.responseText||"{}");}catch(e){}
    if(!(result.user||result.id))return;
    var state=result.access_token&&result.refresh_token?"ready":"confirm";
    var url="registration-success.html?state="+state;
    if(/^[a-z][a-z0-9_-]{3,19}$/i.test(username))url+="&user="+encodeURIComponent(username);
    window.location.assign(url);
   });
  }
  return originalSend.apply(this,arguments);
 };
})();
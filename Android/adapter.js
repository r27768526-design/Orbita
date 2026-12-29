const result={pages:[]};
globalThis.orbitAndroidRead=()=>result.done?JSON.stringify(result):null;
const send=async(command,data)=>{
  switch(command){
    case 'resume': {
      for(const k of Object.keys(result))delete result[k];
      result.pages=[];result.events=[];
      const cfg=globalThis.orbitConfig||{};
      const apiOnly=!cfg.scripts||cfg.planOnly;
      const useAPI=apiOnly||cfg.api!==false;
      if(!useAPI){
        try{
          const r=await fetch('/api/myschool/v2/auth/student?role=student',{credentials:'same-origin',mode:'same-origin',cache:'no-store',redirect:'error',signal:AbortSignal.timeout(8000)});
          if(r.status!==200)throw Error();
          const people=await boundedJSON(r),id=people[0]?.student_id;
          if(!Array.isArray(people)||people.length!==1||typeof id!=='string'||!id.trim()||id.length>160||!await confirmStudent(id))throw Error();
        }catch{result.denied=result.done=true;return {ok:false}}
      }
      return {ok:true,run:true,apiOnly,useAPI,quiet:!!cfg.quiet,fastAPI:!!cfg.fast,weekOnly:!!cfg.weekOnly,
        planOnly:!!cfg.planOnly,nextOnly:!!cfg.nextOnly,onlyDates:cfg.onlyDates,savedDays:globalThis.orbitSavedDays||[],courses:[]};
    }
    case 'profileCheck':result.profile=data;break;
    case 'apiEvent':
      if(result.events.length<80)result.events.push({name:data.event,n:Number(data.code)||0});
      break;
    case 'page':case 'apiPage':
      if(command==='page')result.web=true;
      result.pages.push(data);break;
    case 'apiGrades':case 'snapshot':
      if(command==='snapshot')result.web=true;
      result.grades=data;break;
    case 'save':
      result.web=true;
      if(data?.grades)(result.subjects??=[]).push(data);
      break;
    case 'apiAnnual':result.annual=data;break;
    case 'apiPartialGrades':result.incompleteGrades=data;result.partial=true;break;
    case 'apiPartialAnnual':result.incompleteAnnual=data;result.partial=true;break;
    case 'report':result.partial=!!(result.partial||data.stopped||data.skipped||data.missedDates?.length);result.done=true;break;
    case 'apiAccessDenied':case 'differentProfile':case 'login':case 'connection':case 'vpn':
      result.denied=result.done=true;break;
  }
  return {ok:true};
};

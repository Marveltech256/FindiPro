{{flutter_js}}
{{flutter_build_config}}
_flutter.loader.load({onEntrypointLoaded:async function(engineInitializer){
  try{const appRunner=await engineInitializer.initializeEngine();await appRunner.runApp();document.getElementById('loading')?.remove();}
  catch(error){document.getElementById('load-error').textContent='FindiPro could not start. Check your connection and reload this page.';console.error('FindiPro startup failed',error);}
}});
